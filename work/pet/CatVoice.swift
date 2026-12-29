import Foundation
import AVFoundation

// No PCM is retained by the voice profile. Each observation describes 5 ms of a call.
struct VoiceFrame {
    var hz: Double
    var level: Double
    var confidence: Double
    var airColor: Double = 0
    var color: [Double]    // harmonic amplitudes normalized to unit energy
}

struct Meow {
    let frames: [VoiceFrame]
    var seconds: Double { Double(frames.count) * 0.005 }
    var median: Double { frames.map(\.hz).sorted()[frames.count / 2] }
}

struct CatVoice {
    static let rate = 24000
    static let harmonics = 14
    let calls: [Meow]

    enum Failure: LocalizedError {
        case invalidAudio, noCalls
        var errorDescription: String? {
            switch self {
            case .invalidAudio: return "无法读取音频，请选择 30 秒以内的有效录音。"
            case .noCalls: return "没有找到清晰的猫叫。请选一段少杂音、无人声的录音，每声之间留一点停顿。"
            }
        }
    }

    // Keep the most energetic channel, avoiding phase cancellation of stereo microphones.
    private static func read(_ url: URL) throws -> [Double] {
        let f = try AVAudioFile(forReading: url)
        let format = f.processingFormat
        let sr = format.sampleRate
        guard sr >= 8000, sr <= 192000, f.length > 0,
              f.length <= Int64(sr * 30.15), (1...8).contains(format.channelCount),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(f.length))
        else { throw Failure.invalidAudio }
        try f.read(into:buffer)
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else {throw Failure.invalidAudio}
        let n = Int(buffer.frameLength)
        var channel = 0, best = -1.0
        for c in 0..<Int(format.channelCount) {
            var e = 0.0
            for i in stride(from:0,to:n,by:7) { let x = Double(data[c][i]); e += x*x }
            if e > best { channel = c; best = e }
        }
        let outRate = Double(rate)
        let count = Int(Double(n) * outRate / sr)
        guard let inFmt = AVAudioFormat(standardFormatWithSampleRate:sr,channels:1),
              let mono = AVAudioPCMBuffer(pcmFormat:inFmt,frameCapacity:buffer.frameLength),
              let outFmt = AVAudioFormat(standardFormatWithSampleRate:outRate,channels:1),
              let output = AVAudioPCMBuffer(pcmFormat:outFmt,frameCapacity:AVAudioFrameCount(count + 128)),
              let converter = AVAudioConverter(from:inFmt,to:outFmt) else {throw Failure.invalidAudio}
        mono.frameLength = buffer.frameLength
        mono.floatChannelData![0].update(from:data[channel],count:n)
        var sent = false
        var err: NSError?
        let status = converter.convert(to:output,error:&err) { _,result in
            if sent { result.pointee = .endOfStream; return nil }
            sent = true; result.pointee = .haveData; return mono
        }
        if let e = err { throw e }
        guard status != .error, output.frameLength > 0 else {throw Failure.invalidAudio}
        let p = output.floatChannelData![0]
        var x = [Double](repeating:0,count:Int(output.frameLength))
        var dc = 0.0
        for i in x.indices {
            let s = Double(p[i])
            guard s.isFinite else {throw Failure.invalidAudio}
            dc += 0.044 * (s - dc)
            x[i] = s - dc
        }
        return x
    }

    init(url: URL) throws {
        let x = try Self.read(url)
        let radius = 192, step = 120
        guard x.count > radius*2+step else {throw Failure.noCalls}
        let centers = Array(stride(from:radius,to:x.count-radius,by:step))
        let power = centers.map { center -> Double in
            var sum = 0.0
            for j in center-120..<center+120 {sum += x[j]*x[j]}
            return sqrt(sum/240)
        }
        let sorted = power.sorted()
        let loud = sorted[Int(0.985*Double(sorted.count))]
        let bed = sorted[Int(0.20*Double(sorted.count))]
        let gate = max(0.00006, loud*0.032, min(bed*3.6,loud*0.18))
        guard loud > gate else {throw Failure.noCalls}

        let window = (0..<(radius*2)).map {0.5 - 0.5*cos(.pi*Double($0)/Double(radius))}
        var features = [VoiceFrame]()
        var scores = [Double](repeating:0,count:83)
        for (index,c) in centers.enumerated() {
            let level = power[index]
            if level < gate*0.42 {
                features.append(VoiceFrame(hz:0,level:level,confidence:0,color:[]))
                continue
            }
            // Normalized correlation, including a parabolic refinement to sub-sample pitch.
            for lag in 18...82 {
                var a=0.0, b=0.0, ab=0.0
                let begin = c - 138 - lag/2
                for j in begin..<(begin+276) {
                    let u=x[j], v=x[j+lag]
                    a += u*u; b += v*v; ab += u*v
                }
                scores[lag] = ab / sqrt(a*b + 1e-20)
            }
            var best = -10.0, period = 35
            for lag in 19...81 where scores[lag] >= scores[lag-1] && scores[lag] > scores[lag+1] {
                let merit = scores[lag] - 0.0018*Double(lag)
                if merit > best {best = merit; period = lag}
            }
            let a=scores[period-1], b=scores[period], d=scores[period+1]
            let fraction = max(-0.5,min(0.5,(a-d)/(2*(a+d-2*b)-1e-12)))
            let hz = Double(Self.rate)/(Double(period)+fraction)
            features.append(VoiceFrame(hz:hz,level:level,confidence:best < 0 ? 0 : b,color:[]))
        }
        let voiced = features.indices.filter {
            let f=features[$0]
            return f.level > gate && f.confidence > 0.52 && f.hz >= 345 && f.hz < 1210
        }
        var spans = [ClosedRange<Int>]()
        for k in voiced {
            if let old=spans.last, k - old.upperBound <= 20 {
                spans[spans.count-1] = old.lowerBound...k
            } else {spans.append(k...k)}
        }
        var units = [Meow]()
        for span in spans where span.count >= 32 && span.count < 700 {
            let region = max(span.lowerBound-6,0)...min(span.upperBound+7,features.count-1)
            var f = Array(features[region])
            let indices = f.indices.filter { f[$0].confidence > 0.55 && f[$0].hz >= 345 && f[$0].level > gate*0.85 }
            guard indices.count > span.count/2 else {continue}
            let pitch = indices.map { f[$0].hz }.sorted()
            let middle = pitch[pitch.count/2]
            guard middle >= 385 && middle < 1100 else {continue}
            // Interpolate short unvoiced edges and correct isolated pitch halving/doubling.
            var cursor=0
            for i in f.indices {
                while cursor+1 < indices.count && indices[cursor+1] < i {cursor+=1}
                let l=indices[cursor], r=indices[min(cursor+1,indices.count-1)]
                let mix = max(0,min(1,Double(i-l)/Double(max(r-l,1))))
                var h = f[l].hz + mix*(f[r].hz-f[l].hz)
                if h > middle*1.76 {h *= 0.5}
                if h < middle*0.59 {h *= 2}
                f[i].hz=h
            }
            let track=f.map(\.hz)
            let peak = f.map(\.level).max()!
            for i in f.indices {
                let low=max(0,i-2), high=min(f.count-1,i+2)
                let local=track[low...high].sorted()
                let med=local[local.count/2]
                f[i].hz = abs(track[i]-med) > med*0.09 ? med:0.80*track[i]+0.20*med
                let start=centers[region.lowerBound+i]-radius
                var amps = [Double](repeating:0,count:Self.harmonics)
                var energy=0.0
                for harmonic in 1...Self.harmonics {
                    let freq=f[i].hz*Double(harmonic)
                    if freq>11000 {break}
                    let theta = -2 * Double.pi*freq/Double(Self.rate)
                    let co=cos(theta), si=sin(theta)
                    var u=1.0, v=0.0, re=0.0, im=0.0
                    for j in window.indices {
                        let s = window[j]*x[start+j]
                        re += s*u; im += s*v
                        (u,v) = (u*co-v*si,u*si+v*co)
                    }
                    let e=re*re+im*im
                    amps[harmonic-1]=sqrt(e)
                    energy += e
                }
                // Estimate upper vs lower inter-harmonic energy, away from the tonal peaks.
                var lowNoise=0.0, highNoise=0.0
                for partial in [1.5,2.5,4.5,6.5] {
                    let w=2*Double.pi*f[i].hz*partial/Double(Self.rate)
                    let co=cos(w),si=sin(w)
                    var re=0.0,im=0.0,cs=1.0,sn=0.0
                    for j in window.indices {
                        let sample=window[j]*x[start+j]
                        re+=sample*cs;im+=sample*sn
                        (cs,sn)=(cs*co-sn*si,sn*co+cs*si)
                    }
                    let power=re*re+im*im
                    if partial<3 {lowNoise+=power} else {highNoise+=power}
                }
                f[i].airColor=sqrt(highNoise/(lowNoise+highNoise+1e-14))
                let scale=1/sqrt(energy+1e-16)
                f[i].color=amps.map{$0*scale}
                f[i].level = min(1,max(0,f[i].level-gate*0.16)/peak)
            }
            // Near silence, reflections often overtake the falling fundamental.
            // Ease the final 90 ms toward the last reliable pitch rather than tracking a spike.
            let tip=f.count-20
            let anchor=f[tip].hz
            let slope=min(0,max(-2,(anchor-f[tip-9].hz)/9))
            for i in (tip+1)..<f.count {
                let t=Double(i-tip)
                let ceiling=anchor+min(12,t*3)+t*slope
                f[i].hz=min(f[i].hz,ceiling+max(0,f[i].hz-ceiling)*0.045)
                f[i].level *= min(1.0,Double(f.count-1-i)/14.0)
            }
            units.append(Meow(frames:f))
        }
        guard !units.isEmpty else {throw Failure.noCalls}
        calls = units
    }
}

enum Calling: String,CaseIterable {
    case pet, food, play, wake
    var title: String {
        switch self {
        case .pet: return "摸头"
        case .food: return "喂食"
        case .play: return "玩球"
        case .wake: return "睡醒"
        }
    }
}

private struct VoiceRandom {
    var state:UInt64
    mutating func unit() -> Double {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return Double((z ^ (z >> 31)) >> 11) * 0x1p-53
    }
    mutating func pick(_ a:Double,_ b:Double) -> Double { a + unit()*(b-a) }
}

struct MeowSynth {
    let profile:CatVoice
    private var recent=[Int]()
    private var random:VoiceRandom
    private(set) var lastSources=[Int]()
    private(set) var lastPitch=[Double]()
    init(_ voice:CatVoice, seed:UInt64=UInt64.random(in:1...UInt64.max)){
        profile=voice; random=VoiceRandom(state:seed)
    }

    // A weighted draw favours different contours in each situation. Recently used
    // lead contours are held out even when actions alternate.
    private mutating func choose(_ intent:Calling, excluding:Set<Int>) -> Int {
        var top = -Double.infinity, winner=0
        for (index,call) in profile.calls.enumerated() where !excluding.contains(index) {
            let f=call.median
            let t=call.seconds
            let criterion: Double
            switch intent {
            case .pet: criterion = pow((t-0.90)/0.54,2) + pow((f-650)/145,2)
            case .food: criterion = pow((t-1.22)/0.57,2) + pow((f-735)/160,2)
            case .play: criterion = pow((t-0.68)/0.37,2) + pow((f-780)/136,2)
            case .wake: criterion = pow((t-1.03)/0.55,2) + pow((f-600)/125,2)
            }
            let score = -criterion - log(-log(max(1e-15,random.unit())))
            if score > top {top=score;winner=index}
        }
        return winner
    }

    private func at(_ source:Meow,_ x:Double)->VoiceFrame {
        let z=max(0,min(1,x))*Double(source.frames.count-1)
        let i=Int(z),q=z-Double(i)
        let a=source.frames[i], b=source.frames[min(i+1,source.frames.count-1)]
        var v=a
        v.hz += (b.hz-a.hz)*q
        v.level += (b.level-a.level)*q
        v.airColor += (b.airColor-a.airColor)*q
        v.confidence += (b.confidence-a.confidence)*q
        for k in v.color.indices {v.color[k] += (b.color[k]-a.color[k])*q}
        return v
    }

    mutating func synthesize(_ intent:Calling) -> [Float] {
        let count=profile.calls.count
        let i=choose(intent,excluding:Set(recent))
        let j=count>1 ? choose(intent,excluding:[i]):i
        let k=count>2 ? choose(intent,excluding:[i,j]):j
        lastSources=[i,j,k]
        recent.append(i)
        recent=Array(recent.suffix(min(4,count-1)))
        let a=profile.calls[i], b=profile.calls[j], c=profile.calls[k]
        let hzMode:Double, lengthMode:Double, volume:Double, tilt:Double, drop:Double
        switch intent {
        case .pet:  (hzMode,lengthMode,volume,tilt,drop)=(0.99,0.97,0.85,-0.055,0.042)
        case .food: (hzMode,lengthMode,volume,tilt,drop)=(1.01,1.08,1.00,0.040,0.012)
        case .play: (hzMode,lengthMode,volume,tilt,drop)=(1.065,0.76,0.91,0.065,-0.035)
        case .wake: (hzMode,lengthMode,volume,tilt,drop)=(0.94,1.12,0.66,-0.15,0.083)
        }
        let duration=(a.seconds*0.74+b.seconds*0.26)*random.pick(0.88,1.12)*lengthMode
        let steps=max(68,min(420,Int(duration*200)))
        let pitchScale=hzMode*random.pick(0.958,1.046)
        let colorWeight=random.pick(0.19,0.38), freqWeight=random.pick(0.22,0.43)
        let offset=random.pick(-0.075,0.075), lag=random.pick(-0.085,0.09)
        let bend=random.pick(-0.042,0.065)+(intent == .food ? 0.044:0)
        let falling=drop+random.pick(-0.036,0.040)
        let brightness=tilt+random.pick(-0.043,0.032)
        let tremor=random.pick(5.0,9.8), tremorDepth=random.pick(0.002,0.009)
        let phaseStart=random.pick(0,2*Double.pi)
        let onset=random.pick(0.075,0.165)
        let softness=random.pick(0.09,0.15)
        let harmonics=CatVoice.harmonics
        let roll=(0..<harmonics).map { min(1.45,exp(Double($0)*brightness)) }
        var targets=[[Double]](),air=[Double](),colorTrack=[Double]()
        lastPitch.removeAll(keepingCapacity:true)
        for frame in 0...steps {
            let u=Double(frame)/Double(steps), arc=sin(.pi*u)
            let f=at(a,u+offset*arc), g=at(b,u+lag*arc), h=at(c,u-offset*arc)
            let w=freqWeight+0.095*sin(phaseStart+u*4)
            let base=exp((1-w)*log(f.hz)+w*log(g.hz))
            let vibrato=tremorDepth*sin(2 * .pi*tremor*u*duration+phaseStart)*arc
            let opening=exp(-pow((u-0.064)/softness,2))
            let note=base*pitchScale*(1+bend*arc-falling*(u-0.45)+vibrato-onset*opening)
            let pitch=max(300,min(1310,note))
            lastPitch.append(pitch)
            let tail=min(1,Double(steps-frame)/min(23,Double(steps)*0.19))
            let gate=min(1,Double(frame)/7)*tail*tail*(3-2*tail)
            let gain=pow(sin(gate * .pi/2),2)*(0.68*f.level+0.22*g.level+0.10*h.level)*(1.0-0.38*opening)
            var amps=[Double](repeating:0,count:harmonics)
            var norm=0.0
            for m in amps.indices {
                let tone=(0.83-colorWeight)*f.color[m]+colorWeight*h.color[m]+0.17*g.color[m]
                let safe=max(0,min(1,(11500-pitch*Double(m+1))/1600))
                let resonance=1.0+0.24*exp(-pow((Double(m+1)*pitch-1990)/1240,2))
                amps[m]=tone*roll[m]*safe*resonance*(m>0 ? 1.0-0.34*opening:1.0)
                norm += amps[m]*amps[m]
            }
            let scale=gain/sqrt(max(norm,0.001))
            for m in amps.indices {amps[m] *= scale}
            targets.append(amps)
            let grain=sqrt(max(0,1-f.confidence))
            let color=0.75*f.airColor+0.25*h.airColor
            colorTrack.append(0.72*(colorTrack.last ?? color)+0.28*color)
            air.append(gain*(0.013+0.14*grain+0.022*(1-tail)))
        }

        // Continuous phase across every 5 ms control period. Add only synthesized
        // breath noise and slight flutter, with a fresh phase relationship per call.
        let stride=CatVoice.rate/200
        let twoPi=2*Double.pi
        let offsets=(0..<harmonics).map{_ in random.pick(-Double.pi,Double.pi)}
        var phase=random.pick(0,twoPi),smoothed=0.0, midBand=0.0, jitter=0.0
        var pcm=[Float](repeating:0,count:steps*stride)
        var maximum=0.0,energy=0.0
        for block in 0..<steps {
            let a0=targets[block],a1=targets[block+1]
            let h0=lastPitch[block], dh=lastPitch[block+1]-h0
            for p in 0..<stride {
                let r=Double(p)/Double(stride)
                let noise=random.unit()*2-1
                jitter=0.93*jitter+0.07*noise
                phase += twoPi*(h0+r*dh)*(1+0.021*jitter)/Double(CatVoice.rate)
                if phase>=twoPi {phase-=twoPi}
                var v=0.0
                for m in 0..<harmonics {
                    let amp=a0[m]+(a1[m]-a0[m])*r
                    if amp>0.000025 {v += amp*sin(Double(m+1)*phase+offsets[m])}
                }
                smoothed += (noise-smoothed)*0.16
                midBand += (noise-midBand)*0.59
                let mix=colorTrack[block]+r*(colorTrack[block+1]-colorTrack[block])
                let breath=(midBand-smoothed)*(2.1-0.86*mix)+(noise-midBand)*(0.18+0.97*mix)
                v += breath*(air[block]+r*(air[block+1]-air[block]))
                maximum=max(maximum,abs(v));energy+=v*v
                pcm[block*stride+p]=Float(v)
            }
        }
        let rms=sqrt(energy/Double(pcm.count))
        let level=volume*random.pick(0.91,1.02)
        let factor=Float(min(0.77/max(maximum,0.001),level*0.135/max(rms,0.001)))
        for p in pcm.indices {pcm[p]*=factor}
        // Faint early reflections, no recorded impulse response.
        let reflections=[(163,0.078),(271,-0.048),(436,0.039),(728,0.025),(979,-0.017)]
        var out=pcm + [Float](repeating:0,count:1024)
        for (offset,amount) in reflections {
            for j in pcm.indices {out[j+offset]+=pcm[j]*Float(amount)}
        }
        for j in out.indices {out[j] *= 0.88}
        return out
    }
    static func wav(_ pcm:[Float])->Data {
        var data=Data()
        func tag(_ x:String){data.append(contentsOf:x.utf8)}
        func le<T:FixedWidthInteger>(_ x:T){
            var y=x.littleEndian
            withUnsafeBytes(of:&y){ data.append(contentsOf:$0) }
        }
        let bytes=UInt32(pcm.count*2)
        tag("RIFF");le(36+bytes);tag("WAVEfmt ");le(UInt32(16))
        le(UInt16(1));le(UInt16(1));le(UInt32(CatVoice.rate));le(UInt32(CatVoice.rate*2))
        le(UInt16(2));le(UInt16(16));tag("data");le(bytes)
        let samples=pcm.map{Int16((max(-1,min(1,$0))*32767).rounded()).littleEndian}
        samples.withUnsafeBytes{data.append(contentsOf:$0)}
        return data
    }
}
