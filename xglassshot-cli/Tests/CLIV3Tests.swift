import XCTest
import AVFoundation
import CoreGraphics
import ImageIO
@testable import xglassshot

final class CLIV3FlagParsingTests: XCTestCase {

    func testRecordDirectCommandParsesAllV3Flags() throws {
        let command = try RecordCommand.parse([
            "--app", "ReadOwl",
            "--duration", "6.5",
            "--no-cursor",
            "--audio",
            "--fps", "30",
            "--backdrop", "aurora",
            "--aspect", "16:9",
            "--preset", "social",
            "--quality", "high",
            "--output", "/tmp/demo.mp4"
        ])
        XCTAssertEqual(command.app, "ReadOwl")
        XCTAssertEqual(command.duration, 6.5)
        XCTAssertTrue(command.noCursor)
        XCTAssertTrue(command.audio)
        XCTAssertEqual(command.fps, 30)
        XCTAssertEqual(command.backdrop, "aurora")
        XCTAssertEqual(command.aspect, "16:9")
        XCTAssertEqual(command.preset, "social")
        XCTAssertEqual(command.quality, "high")
        XCTAssertEqual(command.output, "/tmp/demo.mp4")
    }

    func testRecordDirectDefaults() throws {
        let command = try RecordCommand.parse(["--window-id", "42"])
        XCTAssertEqual(command.windowId, 42)
        XCTAssertFalse(command.noCursor)
        XCTAssertFalse(command.audio)
        XCTAssertEqual(command.fps, 60)
        XCTAssertNil(command.backdrop)
        XCTAssertEqual(command.aspect, "original")
        XCTAssertEqual(command.preset, "master")
        XCTAssertNil(command.duration)
    }

    func testRecordStartParsesStudioFlags() throws {
        let command = try RecordStart.parse([
            "--app", "Ontide",
            "--no-cursor",
            "--audio",
            "--fps", "60",
            "--quality", "high"
        ])
        XCTAssertEqual(command.app, "Ontide")
        XCTAssertTrue(command.noCursor)
        XCTAssertTrue(command.audio)
        XCTAssertEqual(command.fps, 60)
    }

    func testRecordDaemonParsesStudioFlags() throws {
        let command = try RecordDaemon.parse([
            "--output", "/tmp/rec.mov",
            "--window-id", "7",
            "--no-cursor",
            "--audio",
            "--fps", "30"
        ])
        XCTAssertEqual(command.output, "/tmp/rec.mov")
        XCTAssertEqual(command.windowId, 7)
        XCTAssertTrue(command.noCursor)
        XCTAssertTrue(command.audio)
        XCTAssertEqual(command.fps, 30)
    }

    func testBeautifyVideoCommandParsesAllFlags() throws {
        let command = try BeautifyVideoCommand.parse([
            "/tmp/input.mov",
            "--backdrop", "midnight",
            "--aspect", "9:16",
            "--trim-start", "1.2",
            "--trim-end", "8.4",
            "--preset", "gif",
            "--output", "/tmp/out.gif"
        ])
        XCTAssertEqual(command.input, "/tmp/input.mov")
        XCTAssertEqual(command.backdrop, "midnight")
        XCTAssertEqual(command.aspect, "9:16")
        XCTAssertEqual(command.trimStart, 1.2)
        XCTAssertEqual(command.trimEnd, 8.4)
        XCTAssertEqual(command.preset, "gif")
        XCTAssertEqual(command.output, "/tmp/out.gif")
    }

    func testBeautifyVideoDefaults() throws {
        let command = try BeautifyVideoCommand.parse(["/tmp/input.mov"])
        XCTAssertEqual(command.backdrop, "aurora")
        XCTAssertEqual(command.aspect, "original")
        XCTAssertEqual(command.preset, "master")
        XCTAssertNil(command.trimStart)
        XCTAssertNil(command.trimEnd)
        XCTAssertNil(command.output)
    }

    func testSharedV3OptionParsers() {
        XCTAssertEqual(VideoBackdrop(cliValue: "peach"), .peach)
        XCTAssertEqual(VideoBackdrop(cliValue: "AURORA"), .aurora)
        XCTAssertNil(VideoBackdrop(cliValue: "neon"))
        XCTAssertEqual(VideoAspect(cliValue: "16:9"), .wide)
        XCTAssertEqual(VideoAspect(cliValue: "9:16"), .vertical)
        XCTAssertNil(VideoAspect(cliValue: "4:3"))
        XCTAssertEqual(VideoExportPreset(cliValue: "social"), .social)
        XCTAssertEqual(VideoExportPreset(cliValue: "gif"), .gif)
        XCTAssertNil(VideoExportPreset(cliValue: "raw"))
    }

    func testCapabilitiesAdvertiseV3CommandsAndOptions() throws {
        let data = Data(CapabilitiesCommand.jsonString().utf8)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let commands = try XCTUnwrap(root["commands"] as? [[String: Any]])
        let byName = Dictionary(uniqueKeysWithValues: commands.compactMap { command -> (String, [String: Any])? in
            guard let name = command["name"] as? String else { return nil }
            return (name, command)
        })
        let recordOptions = Set(try XCTUnwrap(byName["record"]?["options"] as? [String]))
        for option in ["--no-cursor", "--audio", "--fps", "--backdrop", "--aspect", "--preset", "--duration", "--app", "--window-id"] {
            XCTAssertTrue(recordOptions.contains(option), "record missing \(option)")
        }
        let beautifyOptions = Set(try XCTUnwrap(byName["beautify-video"]?["options"] as? [String]))
        for option in ["--backdrop", "--aspect", "--trim-start", "--trim-end", "--preset", "--output"] {
            XCTAssertTrue(beautifyOptions.contains(option), "beautify-video missing \(option)")
        }
        let recordStartOptions = Set(try XCTUnwrap(byName["record start"]?["options"] as? [String]))
        for option in ["--no-cursor", "--audio", "--fps"] {
            XCTAssertTrue(recordStartOptions.contains(option), "record start missing \(option)")
        }
    }
}

final class VideoBeautifyMathCLITests: XCTestCase {
    func testGeometryAndSocialBitrateBudget() {
        let plan = VideoBeautifyMath.plan(sourceSize: CGSize(width: 1200, height: 800),
                                          aspect: .wide, preset: .master)
        XCTAssertEqual(plan.outputSize, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(plan.windowRect.midX, 960, accuracy: 0.01)
        XCTAssertEqual(plan.windowRect.midY, 540, accuracy: 0.01)
        XCTAssertEqual(plan.windowRect.width / plan.windowRect.height, 1.5, accuracy: 0.005)
        XCTAssertGreaterThan(plan.windowRect.minX, 0)
        XCTAssertGreaterThan(plan.windowRect.minY, 0)

        for duration in [2.0, 12.0, 45.0] {
            let bitrate = VideoBeautifyMath.socialTargetBitrate(duration: duration, hasAudio: true)
            let bytes = (Double(bitrate) * duration + Double(VideoBeautifyMath.socialAudioBitrate) * duration) / 8.0
            XCTAssertLessThan(bytes, 3_000_000)
        }
    }

    func testTrimValidation() throws {
        let range = try VideoBeautifyMath.resolveTrimRange(duration: 12, trimStart: -2, trimEnd: 30)
        XCTAssertEqual(range.lowerBound, 0)
        XCTAssertEqual(range.upperBound, 12)
        XCTAssertThrowsError(try VideoBeautifyMath.resolveTrimRange(duration: 12, trimStart: 6, trimEnd: 5))
    }
}

final class CLIV3ExportIntegrationTests: XCTestCase {
    private func createSyntheticMOV(at url: URL, size: CGSize, frameCount: Int, fps: Int32) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height),
                                kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let pixelBuffer = buffer else { throw NSError(domain: "CLIV3", code: 1) }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer),
               let ctx = CGContext(data: base, width: Int(size.width), height: Int(size.height),
                                   bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) {
                ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
                ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }

    func testBeautifyVideoExportsAllPresetsWithTrim() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("input.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 480, height: 300), frameCount: 45, fps: 30)

        let masterURL = dir.appendingPathComponent("master.mp4")
        let master = try await VideoBeautifyExporter.export(
            input: input, output: masterURL,
            options: VideoBeautifyOptions(backdrop: .aurora, aspect: .wide, preset: .master, trimStart: 0.2, trimEnd: 1.0)
        )
        XCTAssertEqual(master.width, 1920)
        XCTAssertEqual(master.height, 1080)
        XCTAssertTrue(FileManager.default.fileExists(atPath: masterURL.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.contains(".sb-") || $0.hasPrefix(".lumicat-export-") }
        XCTAssertTrue(leftovers.isEmpty, "CLI export should not leave staging sidecars: \(leftovers)")

        let socialURL = dir.appendingPathComponent("social.mp4")
        let social = try await VideoBeautifyExporter.export(
            input: input, output: socialURL,
            options: VideoBeautifyOptions(backdrop: .ocean, aspect: .vertical, preset: .social)
        )
        XCTAssertEqual(social.width, 720)
        XCTAssertEqual(social.height, 1280)
        XCTAssertLessThan(social.byteSize, 3_000_000)

        let gifURL = dir.appendingPathComponent("crisp.gif")
        let gif = try await VideoBeautifyExporter.export(
            input: input, output: gifURL,
            options: VideoBeautifyOptions(backdrop: .slate, aspect: .original, preset: .gif, trimStart: 0, trimEnd: 1.0)
        )
        let data = try Data(contentsOf: gifURL)
        XCTAssertTrue(String(decoding: data.prefix(4), as: UTF8.self) == "GIF8")
        XCTAssertEqual(gif.width, 480)
        XCTAssertEqual(gif.height, 300)
        XCTAssertGreaterThan(gif.frameCount, 5)
    }
}
