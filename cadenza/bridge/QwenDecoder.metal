#include <metal_stdlib>
using namespace metal;

// Tensor widths are those of the verified 0.6B export. Weights stay uint8,
// with a per-output scale and zero point. All activations accumulate in float.
struct Dims { uint rows, inner, cols, offset; };

kernel void cq_pack(device const uchar4 *a [[buffer(0)]], device uchar4 *b [[buffer(1)]],
                    constant Dims &d [[buffer(2)]], uint2 pos [[thread_position_in_grid]]) {
    uint ix=pos.y*d.cols+pos.x;
    uchar4 mask=uchar4(d.offset);
    uchar4 x=a[ix]^mask, y=a[ix+d.cols/4]^mask, z=a[ix+d.cols/2]^mask, t=a[ix+3*d.cols/4]^mask;
    uint j=pos.x*d.inner+pos.y;
    b[j]=uchar4(x.x,y.x,z.x,t.x);
    b[j+d.inner/4]=uchar4(x.y,y.y,z.y,t.y);
    b[j+d.inner/2]=uchar4(x.z,y.z,z.z,t.z);
    b[j+3*d.inner/4]=uchar4(x.w,y.w,z.w,t.w);
}

// One output per SIMD group for a single hidden vector.
kernel void cq_vector(device const float4 *a [[buffer(0)]], device const uchar4 *w [[buffer(1)]],
                      device const float2 *scale [[buffer(2)]], device float *out [[buffer(3)]],
                      constant Dims &d [[buffer(4)]], uint simdID [[simdgroup_index_in_threadgroup]],
                      uint groupID [[threadgroup_position_in_grid]], uint lane [[thread_index_in_simdgroup]]) {
    uint row=groupID*4+simdID;
    float2 s=scale[row];
    uint width=d.inner/4;
    float4 sum=0.f;
    // Unroll loads, but keep each lane's FMA chain and the SIMD reduction in order.
    #pragma unroll 8
    for(uint k=lane;k<width;k+=32)
        sum=fma(a[k],float4(w[row*width+k])-s.y,sum);
    float f=simd_sum((sum.x+sum.z)+(sum.y+sum.w));
    if(lane==0)out[row]=f*s.x;
}

// Four consecutive causal predictions share a single read of the vocabulary
// matrix. Match cq_vector's accumulation and reduction order in each row.
kernel void cq_prompt_head(device const float4 *a [[buffer(0)]],device const uchar4 *w [[buffer(1)]],
                           device const float2 *scale [[buffer(2)]],device float *out [[buffer(3)]],
                           constant Dims &d [[buffer(4)]],uint sg [[simdgroup_index_in_threadgroup]],
                           uint group [[threadgroup_position_in_grid]],uint lane [[thread_index_in_simdgroup]]) {
    uint row=group*4+sg,width=d.inner/4;
    float2 s=scale[row];
    float4 sums[4]={};
    for(uint k=lane;k<width;k+=32){
        float4 weights=float4(w[row*width+k])-s.y;
        for(uint i=0;i<4;i++)sums[i]=fma(a[i*width+k],weights,sums[i]);
    }
    for(uint i=0;i<4;i++){
        float4 sum=sums[i];
        float f=simd_sum((sum.x+sum.z)+(sum.y+sum.w));
        if(lane==0)out[i*d.cols+row]=f*s.x;
    }
}

// Prefill: 32 prompt rows x 32 output channels per group, four 16x16 tiles.
// The last group zero-pads the prompt only inside threadgroup memory.
kernel void cq_matrix(device const float4 *a [[buffer(0)]],device const uchar4 *w [[buffer(1)]],
                      device const float2 *scale [[buffer(2)]],device float4 *out [[buffer(3)]],
                      constant Dims &d [[buffer(4)]],uint2 block [[threadgroup_position_in_grid]],
                      uint tid [[thread_index_in_threadgroup]],uint sg [[simdgroup_index_in_threadgroup]]) {
    threadgroup float A[1024], B[1024];
    uint i=(sg/2)*16, j=(sg%2)*16;
    uint m=block.y*32,n=block.x*32;
    uint t=tid/8,u=tid%8;
    simdgroup_float8x8 sums[2][2];
    for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)sums[y][x]=make_filled_simdgroup_matrix<float,8,8>(0.f);
    // Each thread stages rows t and t+16 in registers. Independent device
    // reads can run before all lanes finish using the previous shared tile.
    // Keep the barrier before the stores and zero-pad only missing input rows.
    const uint stride = d.inner / 4;
    const uint first = m + t, second = first + 16;
    const uint wa = (n + t) * stride + u;
    const uint aa = first * stride + u;
    const float z0 = scale[n + t].y, z1 = scale[n + t + 16].y;
    for(uint k=0;k<d.inner;k+=32) {
        const uint col = k / 4;
        float4 a0 = first < d.rows ? a[aa + col] : float4(0);
        float4 a1 = second < d.rows ? a[aa + 16 * stride + col] : float4(0);
        float4 b0 = float4(w[wa + col]) - z0;
        float4 b1 = float4(w[wa + 16 * stride + col]) - z1;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        ((threadgroup float4*)A)[tid] = a0;
        ((threadgroup float4*)A)[tid + 128] = a1;
        ((threadgroup float4*)B)[tid] = b0;
        ((threadgroup float4*)B)[tid + 128] = b1;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        for(uint l=0;l<32;l+=8){
            simdgroup_float8x8 ax[2],bx[2];
            for(uint p=0;p<2;p++){
                simdgroup_load(ax[p],A+(i+p*8)*32+l,32);
                simdgroup_load(bx[p],B+(j+p*8)*32+l,32,ulong2(0),true);
            }
            for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)
                simdgroup_multiply_accumulate(sums[y][x],ax[y],bx[x],sums[y][x]);
        }
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)simdgroup_store(sums[y][x],A+(i+y*8)*32+j+x*8,32);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint c=n+u*4;
    float4 s=float4(scale[c].x,scale[c+1].x,scale[c+2].x,scale[c+3].x);
    for(uint r=t;r<32;r+=16)if(m+r<d.rows)
        out[(m+r)*(d.cols/4)+c/4]=((threadgroup float4*)A)[r*8+u]*s;
}

kernel void cq_rms(device float4 *hidden [[buffer(0)]],device const float4 *delta [[buffer(1)]],
                   device const float4 *scale [[buffer(2)]],device float4 *out [[buffer(3)]],
                   constant uint &add [[buffer(4)]],uint row [[threadgroup_position_in_grid]],
                   uint tid [[thread_index_in_threadgroup]],uint sg [[simdgroup_index_in_threadgroup]],
                   uint lane [[thread_index_in_simdgroup]]) {
    threadgroup float partial[8];
    uint i=row*256+tid;
    float4 x=hidden[i];
    if(add){x+=delta[i];hidden[i]=x;}
    // add == 2 is restricted to one row. Reserve the next row for the
    // earlier state. The normal speech-buffer wipe covers it on every exit.
    if(add==2)out[256+tid]=x;
    float sq=simd_sum(dot(x,x));
    if(!lane)partial[sg]=sq;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float total=simd_sum(lane<8?partial[lane]:0.f);
    out[i]=x*rsqrt(total/1024.f+1e-6f)*scale[tid];
}

// Q and K are normalized per head before applying rotary positions. The
// 8 KV heads are shared by 16 query heads. V is copied without rotation.
kernel void cq_rope(device const float2 *qkv [[buffer(0)]],device const float2 *scales [[buffer(1)]],
                    device const float2 *trig [[buffer(2)]],device float2 *q [[buffer(3)]],
                    device float2 *k [[buffer(4)]],device float2 *v [[buffer(5)]],
                    constant uint &offset [[buffer(6)]],uint2 group [[threadgroup_position_in_grid]],
                    uint sg [[simdgroup_index_in_threadgroup]],uint lane [[thread_index_in_simdgroup]]) {
    uint h=group.x*4+sg, row=group.y,pos=offset+row;
    uint p=row*2048+h*64+lane;
    float2 x=qkv[p],y=qkv[p+32];
    if(h>=24){
        uint dst=pos*512+(h-24)*64+lane;v[dst]=x;v[dst+32]=y;return;
    }
    float inv=rsqrt(simd_sum(dot(x,x)+dot(y,y))/128.f+1e-6f);
    uint s=(h<16?0:64)+lane;
    x=x*inv*scales[s];y=y*inv*scales[s+32];
    float2 t0=trig[pos*64+2*lane],t1=trig[pos*64+2*lane+1];
    float2 c=float2(t0.x,t1.x),sn=float2(t0.y,t1.y);
    float2 a=x*c-y*sn,b=y*c+x*sn;
    if(h<16){uint dst=row*1024+h*64+lane;q[dst]=a;q[dst+32]=b;}
    else{uint dst=pos*512+(h-16)*64+lane;k[dst]=a;k[dst+32]=b;}
}

kernel void cq_attention(device const float4 *q [[buffer(0)]],device const float4 *keys [[buffer(1)]],
                         device const float *values [[buffer(2)]],device float *out [[buffer(3)]],
                         constant uint &offset [[buffer(4)]],uint2 group [[threadgroup_position_in_grid]],
                         uint tid [[thread_index_in_threadgroup]],uint sg [[simdgroup_index_in_threadgroup]],
                         uint lane [[thread_index_in_simdgroup]]) {
    threadgroup float att[1024];
    uint row=group.y,h=group.x,count=offset+row+1;
    float4 query=q[row*512+h*32+lane];
    for(uint p=sg;p<count;p+=4){
        float score=simd_sum(dot(query,keys[p*256+(h/2)*32+lane]));
        if(!lane)att[p]=score*0.0883883476f;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if(!sg) {
        float x=-INFINITY;
        for(uint p=lane;p<count;p+=32)x=max(x,att[p]);
        x=simd_max(x);
        float total=0.f;
        for(uint p=lane;p<count;p+=32){float s=exp(att[p]-x);att[p]=s;total+=s;}
        total=simd_sum(total);
        for(uint p=lane;p<count;p+=32)att[p]/=total;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float v=0;
    for(uint p=0;p<count;++p)v=fma(att[p],values[p*1024+(h/2)*128+tid],v);
    out[row*2048+h*128+tid]=v;
}

kernel void cq_gate(device const float4 *both [[buffer(0)]],device float4 *out [[buffer(1)]],
                    uint i [[thread_position_in_grid]]){
    uint src=(i/768)*1536+i%768;
    float4 g=both[src];
    out[i]=(g/(1.f+exp(-g)))*both[src+768];
}

// Match the pinned INT8 encoder's dynamic activation grid before the late
// feed-forward projections. Compute one range over valid rows only, including
// zero. All 256 threads share the same scale and write disjoint float4s.
kernel void cq_audio_calibrate(device float4 *values [[buffer(0)]],constant uint &count [[buffer(1)]],
                              uint tid [[thread_index_in_threadgroup]],uint sg [[simdgroup_index_in_threadgroup]],
                              uint lane [[thread_index_in_simdgroup]]) {
    threadgroup float2 ranges[8];
    float4 lo=0.f,hi=0.f;
    for(uint i=tid;i<count;i+=256){
        float4 x=values[i];
        lo=min(lo,x);
        hi=max(hi,x);
    }
    float low=simd_min(min(min(lo.x,lo.y),min(lo.z,lo.w)));
    float high=simd_max(max(max(hi.x,hi.y),max(hi.z,hi.w)));
    if(!lane)ranges[sg]=float2(low,high);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float2 bounds=lane<8?ranges[lane]:float2(0);
    low=simd_min(bounds.x);
    high=simd_max(bounds.y);
    float scale=max((high-low)/255.f,1.e-12f);
    float zero=clamp(rint(-low/scale),0.f,255.f);
    // Keep part of the floating-point residual so a small boundary shift
    // near a rounding threshold has less effect on the next layer.
    for(uint i=tid;i<count;i+=256){
        float4 x=values[i];
        float4 rounded=(clamp(rint(x/scale)+zero,0.f,255.f)-zero)*scale;
        values[i]=mix(x,rounded,0.75f);
    }
}

// Audio transformer. The front end produces 13 positions per 100 frames.
// Only the valid part of each 104-position attention window is evaluated.
kernel void cq_audio_norm(device const float4 *input [[buffer(0)]],device float4 *state [[buffer(1)]],
                          device const float4 *bias [[buffer(2)]],device const float4 *params [[buffer(3)]],
                          device float4 *output [[buffer(4)]],constant uint &initial [[buffer(5)]],
                          uint row [[threadgroup_position_in_grid]],uint tid [[thread_index_in_threadgroup]],
                          uint sg [[simdgroup_index_in_threadgroup]],uint lane [[thread_index_in_simdgroup]]) {
    threadgroup float2 partial[7];
    uint ix=row*224+tid;
    float4 x=input[ix]+(initial?bias[(row%13)*224+tid]:bias[tid]+state[ix]);
    state[ix]=x;
    float sum=simd_sum(dot(x,float4(1.f)));
    float sq=simd_sum(dot(x,x));
    if(!lane)partial[sg]=float2(sum,sq);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float2 v=simd_sum(lane<7?partial[lane]:float2(0))/896.f;
    output[ix]=(x-v.x)*rsqrt(max(0.f,v.y-v.x*v.x)+1e-5f)*params[tid]+params[224+tid];
}
kernel void cq_audio_attention(device const float2 *qkv [[buffer(0)]],device const float2 *bias [[buffer(1)]],
                               device float2 *output [[buffer(2)]],constant uint &rows [[buffer(3)]],
                               uint2 g [[threadgroup_position_in_grid]],uint tid [[thread_index_in_threadgroup]],
                               uint sg [[simdgroup_index_in_threadgroup]],uint lane [[thread_index_in_simdgroup]]) {
    threadgroup float weights[104];
    uint pos=g.y, start=(pos/104)*104, count=min(104u,rows-start), h=g.x*32+lane;
    float2 q=qkv[pos*1344+h]+bias[h];
    for(uint r=sg;r<count;r+=4) {
        float2 k=qkv[(start+r)*1344+448+h]+bias[448+h];
        float score=simd_sum(dot(q,k));
        if(!lane)weights[r]=score*0.125f;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if(sg==0) {
        float high=-INFINITY;
        for(uint r=lane;r<count;r+=32)high=max(high,weights[r]);
        high=simd_max(high);
        float sum=0;
        for(uint r=lane;r<count;r+=32){float u=exp(weights[r]-high);weights[r]=u;sum+=u;}
        sum=simd_sum(sum);
        simdgroup_barrier(mem_flags::mem_threadgroup);
        float2 v=0;
        for(uint r=0;r<count;++r)v=fma(weights[r]/sum,qkv[(start+r)*1344+896+h]+bias[896+h],v);
        output[pos*448+h]=v;
    }
}
// Normal CDF approximation (Abramowitz and Stegun 26.2.17).
inline float4 cq_gelu(float4 x){
    float4 t=1.f/(1.f+0.23164189f*abs(x));
    float4 p=(((((1.330274429f*t-1.821255978f)*t+1.781477937f)*t-0.356563782f)*t+0.319381530f)*t);
    float4 v=0.3989422804f*exp(-0.5f*x*x)*p;
    return x*select(v,1.f-v,x>=0.f);
}
kernel void cq_audio_bias(device float4 *input [[buffer(0)]],device const float4 *bias [[buffer(1)]],
                          constant uint &width [[buffer(2)]],uint2 ix [[thread_position_in_grid]]) {
    uint i=ix.y*width+ix.x;
    float4 x=input[i]+bias[ix.x];
    input[i]=width==256?x:cq_gelu(x);
}

// 3x3 strided convolution of a 100 x 128 mel patch into 50 x 64 x 480.
// Four independent output channels per thread. Pad each patch separately.
kernel void cq_front(device const float *mel [[buffer(0)]], device const float4 *w [[buffer(1)]],
                     device const float4 *bias [[buffer(2)]], device float4 *y [[buffer(3)]],
                     uint row [[threadgroup_position_in_grid]], uint ch [[thread_index_in_threadgroup]]) {
    if (ch >= 120) return;
    int t=int(row%50)*2-1, f=int((row/50)%64)*2-1;
    uint base=(row/3200)*12800;
    float4 sum=bias[ch];
    for (int i=0;i<3;++i) for(int j=0;j<3;++j) {
        if(t+j>=0 && t+j<100 && f+i>=0 && f+i<128)
            sum=fma(mel[base+(t+j)*128+f+i],w[(i*3+j)*120+ch],sum);
    }
    y[row*120+ch]=cq_gelu(sum);
}

// Tile the 3x3 patch in threadgroup memory. We never materialize an im2col
// buffer for an entire utterance. The last pass is a 1x1 projection.
kernel void cq_conv(device const float4 *a [[buffer(0)]],device const float4 *w [[buffer(1)]],
                    device const float4 *bias [[buffer(2)]],device float4 *out [[buffer(3)]],
                    constant Dims &d [[buffer(4)]],uint2 block [[threadgroup_position_in_grid]],
                    uint tid [[thread_index_in_threadgroup]],uint sg [[simdgroup_index_in_threadgroup]]) {
    threadgroup float A[1024], B[1024];
    uint i=(sg/2)*16,j=(sg%2)*16,m=block.y*32,n=block.x*32,t=tid/8,u=tid%8;
    uint width=d.offset;
    bool project=width==0;
    uint taps=project?1:9, stride=project?7680:480;
    simdgroup_float8x8 sums[2][2];
    for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)sums[y][x]=make_filled_simdgroup_matrix<float,8,8>(0.f);
    for(uint tap=0;tap<taps;tap++) {
        int from[2];
        for(uint p=0;p<2;++p){
            uint r=m+t+p*16;
            if(project) from[p]=r<d.rows?int(r*1920):-1;
            else {
                int h=(width==25?32:16), iw=(width==25?50:25);
                int ti=(int(r%width)*2-1)+int(tap%3);
                int fi=(int((r/width)%h)*2-1)+int(tap/3);
                int batch=int(r/width)/h;
                from[p]=r<d.rows && ti>=0 && ti<iw && fi>=0 && fi<h*2 ?
                    ((batch*2*h+fi)*iw+ti)*120:-1;
            }
        }
        for(uint k=0;k<stride;k+=32) {
            threadgroup_barrier(mem_flags::mem_threadgroup);
            for(uint p=0;p<2;p++) {
                uint r=t+p*16;
                ((threadgroup float4*)A)[r*8+u]=from[p]>=0?a[from[p]+k/4+u]:float4(0);
                ((threadgroup float4*)B)[r*8+u]=w[((n+r)*d.inner+tap*stride+k)/4+u];
            }
            threadgroup_barrier(mem_flags::mem_threadgroup);
            for(uint l=0;l<32;l+=8){
                simdgroup_float8x8 ax[2],bx[2];
                for(uint p=0;p<2;p++){
                    simdgroup_load(ax[p],A+(i+p*8)*32+l,32);
                    simdgroup_load(bx[p],B+(j+p*8)*32+l,32,ulong2(0),true);
                }
                for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)
                    simdgroup_multiply_accumulate(sums[y][x],ax[y],bx[x],sums[y][x]);
            }
        }
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    for(uint y=0;y<2;y++)for(uint x=0;x<2;x++)simdgroup_store(sums[y][x],A+(i+y*8)*32+j+x*8,32);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint c=n/4+u;
    for(uint r=t;r<32;r+=16)if(m+r<d.rows) {
        uint o=m+r;
        float4 y=((threadgroup float4*)A)[r*8+u];
        if(!project)y=cq_gelu(y+bias[c]);
        if(width==13)o=(o/208)*208+o%13*16+(o/13)%16;
        out[o*(d.cols/4)+c]=y;
    }
}
