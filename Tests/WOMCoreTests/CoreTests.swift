import XCTest
@testable import WOMCore

final class LooseVersionTests: XCTestCase {
    func testParsing() {
        XCTAssertEqual(LooseVersion("v1.2.3").components, [1, 2, 3])
        XCTAssertEqual(LooseVersion("11.23").components, [11, 23])
        XCTAssertEqual(LooseVersion("10.0_1").components, [10, 0, 1])
        XCTAssertEqual(LooseVersion("wine-11.23").components, [11, 23])
        XCTAssertEqual(LooseVersion("1.4.0-beta.2").components, [1, 4, 0])
        XCTAssertFalse(LooseVersion("latest").isValid)
    }

    func testComparison() {
        XCTAssertTrue(LooseVersion("1.0.1") > LooseVersion("1.0.0"))
        XCTAssertTrue(LooseVersion("1.10.0") > LooseVersion("1.9.9"))
        XCTAssertTrue(LooseVersion("11.23") > LooseVersion("11.3"))
        XCTAssertEqual(LooseVersion("1.0"), LooseVersion("1.0.0"))
        XCTAssertEqual(Set([LooseVersion("1.0"), LooseVersion("1.0.0")]).count, 1)
        XCTAssertFalse(LooseVersion("1.0.0") > LooseVersion("v1.0.0"))
    }
}

final class ShellWordsTests: XCTestCase {
    func testSplit() {
        XCTAssertEqual(ShellWords.split("--a b"), ["--a", "b"])
        XCTAssertEqual(ShellWords.split("  --path \"C:\\Program Files\\App\" -x  "), ["--path", "C:\\Program Files\\App", "-x"])
        XCTAssertEqual(ShellWords.split("'tek tırnak' çift\\ boşluk"), ["tek tırnak", "çift boşluk"])
        XCTAssertEqual(ShellWords.split("\"\""), [""])
        XCTAssertEqual(ShellWords.split("/in C:\\Temp\\a.txt /q"), ["/in", "C:\\Temp\\a.txt", "/q"])
        XCTAssertEqual(ShellWords.split("\"say \\\"hi\\\"\""), ["say \"hi\""])
        XCTAssertEqual(ShellWords.split(""), [])
    }

    func testJoinRoundTrip() {
        let args = ["--name", "Hello World", "a\"b", "", "C:\\Temp\\x.txt", "$HOME"]
        XCTAssertEqual(ShellWords.split(ShellWords.join(args)), args)
    }

    func testPosixQuote() {
        XCTAssertEqual(ShellWords.posixQuote("it's"), "'it'\\''s'")
    }
}

final class CatalogTests: XCTestCase {
    func testAssetNameParsing() {
        XCTAssertEqual(WineCatalog.parseAssetName("wine-devel-11.23-macos-x64.tar.xz")?.channel, "devel")
        XCTAssertEqual(WineCatalog.parseAssetName("wine-devel-11.23-macos-x64.tar.xz")?.version, "11.23")
        XCTAssertEqual(WineCatalog.parseAssetName("wine-staging-11.21-macos-x64.tar.xz")?.channel, "staging")
        XCTAssertEqual(WineCatalog.parseAssetName("wine-stable-10.0-osx64.tar.xz")?.version, "10.0")
        XCTAssertNil(WineCatalog.parseAssetName("Source code (zip)"))
        XCTAssertNil(WineCatalog.parseAssetName("wine-devel-11.23-linux-x64.tar.xz"))
        XCTAssertNil(WineCatalog.parseAssetName("wine-crossover-23.7.1-osx64.tar.xz"))
    }

    func testNewestPerChannelFromReleaseJSON() throws {
        let json = """
        [
          {"tag_name": "11.23", "html_url": "https://example.com/11.23", "draft": false, "prerelease": false,
           "assets": [
             {"name": "wine-devel-11.23-macos-x64.tar.xz", "browser_download_url": "https://example.com/d1123", "size": 215000000},
             {"name": "wine-staging-11.23-macos-x64.tar.xz", "browser_download_url": "https://example.com/s1123", "size": 218000000}
           ]},
          {"tag_name": "11.0", "html_url": "https://example.com/11.0", "draft": false, "prerelease": false,
           "assets": [
             {"name": "wine-stable-11.0-macos-x64.tar.xz", "browser_download_url": "https://example.com/st110", "size": 200000000},
             {"name": "wine-devel-11.0-macos-x64.tar.xz", "browser_download_url": "https://example.com/d110", "size": 200000000}
           ]},
          {"tag_name": "10.0", "html_url": "https://example.com/10.0", "draft": false, "prerelease": false,
           "assets": [
             {"name": "wine-stable-10.0-osx64.tar.xz", "browser_download_url": "https://example.com/st100", "size": 190000000}
           ]}
        ]
        """
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: Data(json.utf8))
        let downloads = WineCatalog.downloads(from: releases)
        XCTAssertEqual(downloads.count, 5)
        let newest = WineCatalog.newestPerChannel(downloads)
        XCTAssertEqual(newest.map(\.channel), ["stable", "devel", "staging"])
        XCTAssertEqual(newest.map(\.version), ["11.0", "11.23", "11.23"])
        XCTAssertEqual(WineCatalog.recommended(downloads)?.assetName, "wine-stable-11.0-macos-x64.tar.xz")
        XCTAssertEqual(newest[1].folderName, "wine-devel-11.23")
        XCTAssertEqual(newest[1].displayName, "Wine Devel 11.23")
    }

    func testRecommendedFallsBackToDevel() {
        let items = [
            WineDownload(channel: "staging", version: "11.23", assetName: "a", url: URL(string: "https://e/a")!, size: 1, releasePage: nil),
            WineDownload(channel: "devel", version: "11.23", assetName: "b", url: URL(string: "https://e/b")!, size: 1, releasePage: nil),
        ]
        XCTAssertEqual(WineCatalog.recommended(items)?.channel, "devel")
    }
}

final class UpdateCheckerTests: XCTestCase {
    private func release(_ tag: String, prerelease: Bool = false) -> GitHubRelease {
        GitHubRelease(tagName: tag, name: tag, htmlURL: URL(string: "https://github.com/x/y/releases/\(tag)")!,
                      body: "notlar", draft: false, prerelease: prerelease, publishedAt: nil,
                      assets: [GitHubAsset(name: "WindowsOnMac.dmg", browserDownloadURL: URL(string: "https://e/WindowsOnMac.dmg")!, size: 10)])
    }

    func testNewerReleaseDetected() {
        let update = AppUpdateChecker.evaluate(release: release("v1.2.0"), currentVersion: "1.1.9")
        XCTAssertEqual(update?.version, "1.2.0")
        XCTAssertEqual(update?.downloadURL.lastPathComponent, "WindowsOnMac.dmg")
    }

    func testSameOrOlderIgnored() {
        XCTAssertNil(AppUpdateChecker.evaluate(release: release("v1.0.0"), currentVersion: "1.0.0"))
        XCTAssertNil(AppUpdateChecker.evaluate(release: release("v0.9.0"), currentVersion: "1.0.0"))
        XCTAssertNil(AppUpdateChecker.evaluate(release: release("v2.0.0", prerelease: true), currentVersion: "1.0.0"))
    }
}

final class CommandBuilderTests: XCTestCase {
    func testArguments() {
        XCTAssertEqual(WineCommandBuilder.arguments(forFile: "/Users/me/App.exe", userArguments: ["--x"]), ["/Users/me/App.exe", "--x"])
        XCTAssertEqual(WineCommandBuilder.arguments(forFile: "/Users/me/Setup.MSI"), ["msiexec", "/i", "Z:\\Users\\me\\Setup.MSI"])
        XCTAssertEqual(WineCommandBuilder.arguments(forFile: "/tmp/run.bat", userArguments: ["a"]), ["cmd", "/c", "Z:\\tmp\\run.bat", "a"])
        XCTAssertEqual(WineCommandBuilder.arguments(forFile: "/p/drive_c/x/App.lnk"), ["start", "/unix", "/p/drive_c/x/App.lnk"])
        XCTAssertEqual(WineCommandBuilder.arguments(forFile: "/p/drive_c/setup.msi", driveC: "/p/drive_c"), ["msiexec", "/i", "C:\\setup.msi"])
    }

    func testWindowsPath() {
        XCTAssertEqual(WinePath.windowsPath(forUnixPath: "/Users/me/a b/c.exe"), "Z:\\Users\\me\\a b\\c.exe")
        XCTAssertEqual(WinePath.windowsPath(forUnixPath: "/b/drive_c/Program Files/x.exe", driveC: "/b/drive_c"), "C:\\Program Files\\x.exe")
        XCTAssertEqual(WinePath.windowsPath(forUnixPath: "/b/drive_c", driveC: "/b/drive_c"), "C:\\")
        XCTAssertEqual(WinePath.windowsPath(forUnixPath: "/b/drive_cx/y", driveC: "/b/drive_c"), "Z:\\b\\drive_cx\\y")
    }

    func testRunnable() {
        XCTAssertTrue(WineCommandBuilder.isRunnable(URL(fileURLWithPath: "/a/B.EXE")))
        XCTAssertFalse(WineCommandBuilder.isRunnable(URL(fileURLWithPath: "/a/b.txt")))
    }
}

final class SlugTests: XCTestCase {
    func testSlug() {
        XCTAssertEqual(WOMPaths.slug("Test Ortamı"), "Test-Ortami")
        XCTAssertEqual(WOMPaths.slug("  Çok/Özel: Şey  "), "Cok-Ozel-Sey")
        XCTAssertEqual(WOMPaths.slug("///"), "bottle")
        XCTAssertEqual(WOMPaths.slug("wine-devel-11.23"), "wine-devel-11.23")
    }

    func testEnvironmentVariableParse() {
        XCTAssertEqual(EnvironmentVariable.parse("A=b=c")?.value, "b=c")
        XCTAssertEqual(EnvironmentVariable.parse(" KEY =")?.key, "KEY")
        XCTAssertNil(EnvironmentVariable.parse("=x"))
        XCTAssertNil(EnvironmentVariable.parse("novalue"))
    }
}

final class RegistryTests: XCTestCase {
    func testRegistryFile() {
        let text = RegistryFile.settingsFile(for: BottleSettings(retinaMode: true, commandAsControl: false, dpi: 192))
        XCTAssertTrue(text.hasPrefix("REGEDIT4\r\n"))
        XCTAssertTrue(text.contains("\"RetinaMode\"=\"y\""))
        XCTAssertTrue(text.contains("\"LeftCommandIsCtrl\"=\"n\""))
        XCTAssertTrue(text.contains("\"LogPixels\"=dword:000000c0"))
        XCTAssertTrue(text.contains("[HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]"))
        XCTAssertTrue(text.contains("\"winemenubuilder\"=-"))
    }
}
