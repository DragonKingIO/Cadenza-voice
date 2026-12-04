import Foundation

enum LocalModelRobustnessFixtures {
    final class VAD:LocalTranscriber {
        var vadAvailable=true
        var ranges:[Range<Int>]=[]
        var seen:[Int]=[]
        var decoded:[[Float]]=[]
        func speechSegments(_ s:[Float])->[Range<Int>] {ranges}
        func transcribe(_ s:[Float])->String {seen.append(s.count);decoded.append(s);return "hello"}
    }
    final class Blocking:LocalTranscriber {
        let entered=DispatchSemaphore(value:0),release=DispatchSemaphore(value:0)
        func speechSegments(_ s:[Float])->[Range<Int>] {[]}
        func transcribe(_ s:[Float])->String {entered.signal();_ = release.wait(timeout:.now()+5);return "cancelled text"}
    }
    static func run(_ check:(String,Bool)->Void) {
        func c(_ name:String,_ ok:Bool){check("LocalRobustness "+name,ok)}
        let east=LocalModelCatalog.builtin[0],europe=LocalModelCatalog.builtin[1]
        c("unsupported language never selects arbitrary model",LocalModelCatalog.pick(forLanguages:["ar"],installed:[east,europe])==nil)
        c("fallback requires all intended languages",LocalModelCatalog.covers(east,languages:["zh-CN","en-US"]) && !LocalModelCatalog.covers(europe,languages:["zh","en"]))
        var setting=LocalModelSettings();setting.modelID=east.id
        c("automatic French primary chooses European model",FallbackPolicy.resolvePrimary(settings:setting,ready:[east,europe],recognitionLocale:"fr-FR")?.id==europe.id)
        setting.primaryModelID=east.id
        c("explicit primary preserved independently of system locale",FallbackPolicy.resolvePrimary(settings:setting,ready:[east,europe],recognitionLocale:"fr-FR")?.id==east.id)
        c("incompatible explicit fallback replaced with compatible model",FallbackPolicy.resolveModel(settings:setting,ready:[east,europe],languages:["fr"])?.id==europe.id)
        c("incompatible explicit fallback has no substitute",FallbackPolicy.resolveModel(settings:setting,ready:[east],languages:["fr"])==nil)
        var tencent=CloudASROptions.defaults(.tencent);tencent.model="16k_en"
        c("cloud language independent of unrelated iflytek preference",FallbackPolicy.languages(provider:.tencent,options:tencent,iflytekLanguage:"zh_cn",recognitionLocale:"zh-CN")==["en"])
        c("range validates resumed offset and full length",ResumableDownloader.validRange("bytes 100-999/1000",offset:100,total:1000) && !ResumableDownloader.validRange("bytes 0-999/1000",offset:100,total:1000) && !ResumableDownloader.validRange("bytes 100-999/2000",offset:100,total:1000))
        let vad=VAD(),samples=[Float](repeating:0.1,count:32000)
        c("short noise rejected by VAD before decoding",LocalDecoder.transcribe(samples,with:vad).isEmpty && vad.seen.isEmpty)
        vad.ranges=[8000..<16000]
        c("short speech keeps the complete recording after VAD confirmation",LocalDecoder.transcribe(samples,with:vad)=="hello" && vad.seen==[32000] && vad.decoded.last==samples)
        vad.seen=[];vad.ranges=[20000..<21000,21500..<22500]
        c("pauses in a short sentence do not split model context",LocalDecoder.transcribe(samples,with:vad)=="hello" && vad.seen==[32000])
        vad.seen=[];vad.ranges=[8000..<16000]
        c("legacy benchmark still reproduces short VAD cropping",LocalDecoder.transcribe(samples,with:vad,processing:.legacyBenchmark)=="hello" && vad.seen==[28800])
        vad.seen=[];vad.ranges=[120000..<200000,205000..<310000]
        _=LocalDecoder.transcribe([Float](repeating:0.1,count:480000),with:vad)
        c("long overlapping context margins merge without duplicate audio",vad.seen==[215600])
        vad.seen=[];vad.ranges=[-1..<100,0..<640000]
        c("invalid VAD ranges never index audio",LocalDecoder.transcribe(samples,with:vad).isEmpty && vad.seen.isEmpty)
        c("nonfinite samples rejected",LocalDecoder.transcribe([Float](repeating:.nan,count:16000),with:vad).isEmpty)
        c("infinite samples rejected before audio processing",LocalDecoder.transcribe([Float](repeating:.infinity,count:16000),with:vad).isEmpty)
        c("zero waveform rejected before inference",LocalDecoder.transcribe([Float](repeating:0,count:16000),with:vad).isEmpty)
        vad.seen=[]
        c("under half a second never reaches inference",LocalDecoder.transcribe([Float](repeating:0.1,count:7999),with:vad).isEmpty && vad.seen.isEmpty)
        c("normal speech bypasses noise subtraction and gain",LocalDecoder.recognitionSamples(samples)==samples)
        let faint=(0..<16000).map {Float(sin(Double($0)/20))*0.002}
        let raised=LocalDecoder.recognitionSamples(faint)
        c("faint speech gets bounded gain without losing samples",raised.count==faint.count && raised.allSatisfy{$0.isFinite} && (raised.map(abs).max() ?? 0)>0.015 && (raised.map(abs).max() ?? 1)<=0.021)
        vad.ranges=[0..<800000];vad.seen=[]
        _=LocalDecoder.transcribe([Float](repeating:0.1,count:800000),with:vad)
        c("every long inference call bounded",vad.seen==[400000,400000])
        vad.ranges=[200000..<201000];vad.seen=[]
        _=LocalDecoder.transcribe([Float](repeating:0.1,count:LocalDecoder.directLimit),with:vad)
        c("direct limit keeps the full sentence instead of a VAD fragment",vad.seen==[LocalDecoder.directLimit])
        c("word error metric counts substitutions",LocalModelHealthCheck.errorRate("hello world","hello word",characters:false)==0.5)
        c("character error metric ignores punctuation",LocalModelHealthCheck.errorRate("今天天气很好。","今天天气很好",characters:true)==0)
        let temp=LocalModelFixtures.tempDir("robustness");defer{try? FileManager.default.removeItem(at:temp)}
        let center=LocalModelCenter(root:temp);var entry=east;entry.id="robustness-model";entry.requiredFiles=["model.int8.onnx"]
        center.testInject(entry);let dir=temp.appendingPathComponent(entry.id+"-"+entry.version);try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);try? Data([1]).write(to:dir.appendingPathComponent("model.int8.onnx"));center.testSetInstalled(entry.id,.init(version:entry.version,previous:nil,installedAt:Date()))
        do {
            let saved=dir.appendingPathComponent(".cadenza-model-entry.json");var own=entry;own.changelog="saved beside the model"
            try? JSONEncoder().encode(own).write(to:saved)
            func access(_ mode:Int){try? FileManager.default.setAttributes([.posixPermissions:mode],ofItemAtPath:saved.path)}
            access(0o000);let unreadable=(try? Data(contentsOf:saved)) == nil;let meanwhile=center.installedEntry(entry.id)?.changelog
            access(0o644);let later=center.installedEntry(entry.id)?.changelog
            c("a saved model entry that could not be read is read again",unreadable && meanwhile == entry.changelog && later == own.changelog)
            try? FileManager.default.removeItem(at:saved)
        }
        let cache=LocalTranscriberCache();var loads=0;cache.loader={_,_,_ in loads+=1;return LocalModelFixtures.FakeTranscriber("hello")}
        _=try? cache.transcriber(for:entry.id,center:center)
        var options=LocalRecognitionOptions();options.useITN=false;_=try? cache.transcriber(for:entry.id,center:center,options:options)
        c("option changes invalidate cached model",loads==2)
        if LocalTranscriberLoader.supported {
            let cap=LocalModelFixtures.FakeCapture();let blocking=Blocking();cache.unload();cache.loader={_,_,_ in blocking}
            let recorder=LocalASRRecorder(modelID:entry.id,center:center,cache:cache,capture:cap);var finals=0
            recorder.onFinal={_ in finals+=1};_=recorder.begin();cap.feed(32000);recorder.end()
            var entered=false;_=LocalModelFixtures.wait{if entered{return true};entered=blocking.entered.wait(timeout:.now()) == .success;return entered}
            recorder.abort();blocking.release.signal();_=LocalModelFixtures.wait(0.4){false}
            c("cancel during final decoding never emits text",entered && finals==0)
            cache.unload();cache.loader={_,_,_ in LocalModelFixtures.FakeTranscriber("bounded")}
            var result:String?
            let limitCap=LocalModelFixtures.FakeCapture();let bounded=LocalASRRecorder(modelID:entry.id,center:center,cache:cache,capture:limitCap);bounded.sampleLimit=16000;bounded.onFinal={result=$0};_=bounded.begin();limitCap.feed(17000)
            c("recording limit auto-finishes instead of dropping tail silently",LocalModelFixtures.wait{result != nil} && result=="bounded" && limitCap.stops>0)
        }
        LocalLatencyFixtures.run(check)
    }
}
