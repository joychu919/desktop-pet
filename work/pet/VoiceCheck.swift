import Foundation
import AVFoundation
import CryptoKit
@main struct Sample {
 static func main()throws{
  let args=CommandLine.arguments
  guard args.count>=5, let seed=UInt64(args[2]), let count=Int(args[3]), (1...4096).contains(count) else {
      print("Usage: voice-check source.mp3 seed count output.wav [pet|food|play|wake]")
      return
  }
  let v=try CatVoice(url:URL(fileURLWithPath:args[1]))
  var synth=MeowSynth(v,seed:seed)
  var pcm=[Float](),keys=Set<String>(),melodies=Set<String>()
  var previous = -1
  var seconds=0.0
  var longest=0.0
  let fixed=args.count>5 ? Calling(rawValue:args[5]):nil
  for i in 0..<count{
   let action=fixed ?? Calling.allCases[(i/2)%4]
   let start=ProcessInfo.processInfo.systemUptime
   let sound=synth.synthesize(action)
   let data=MeowSynth.wav(sound)
   let elapsed=ProcessInfo.processInfo.systemUptime-start
   longest=max(longest,elapsed);seconds+=elapsed
   let player=try AVAudioPlayer(data:data)
   precondition(player.duration>=0.33 && player.duration<2.2)
   precondition(sound.allSatisfy{abs($0)<=0.78 && $0.isFinite} && abs(sound[0])<0.001 && abs(sound.last!)<0.001)
   precondition(previous != synth.lastSources.first! || v.calls.count==1)
   previous=synth.lastSources.first!
   keys.insert(Data(SHA256.hash(data:data)).base64EncodedString())
   let pitch=synth.lastPitch
   let notes=(0..<12).map{j in Int(pitch[Int(Double(j+1)*Double(pitch.count)/13)]/10)}
   melodies.insert(String(describing:notes))
   if i<8{
    pcm += [Float](repeating:0,count:i%2==0 ? 14900:9500)
    pcm += sound
    print(i,action.rawValue,synth.lastSources,player.duration,notes)
   }
  }
  print("calls",v.calls.count,"generated",count,"different wav hashes",keys.count,"different pitch patterns",melodies.count,"average ms",seconds*1000/Double(count),"max ms",longest*1000)
  precondition(keys.count == count)
  try MeowSynth.wav(pcm+[Float](repeating:0,count:8400)).write(to:URL(fileURLWithPath:args[4]))
 }
}
