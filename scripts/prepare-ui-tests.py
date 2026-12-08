"""Add a temporary XCTest UI target in the disposable CI checkout only.

Uses Apple's plist parser and the existing project; no third-party project
generator or replacement app. Run only in a fresh CI checkout, after build.
"""
import os
import plistlib
import subprocess
from pathlib import Path


def main():
    if os.environ.get("CI") != "true":
        raise SystemExit("Only run in a disposable CI checkout")
    project = Path("PourPaint.xcodeproj/project.pbxproj")
    parsed = Path(".ai/tmp/ui-project.plist")
    parsed.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["plutil", "-convert", "xml1", "-o", str(parsed), str(project)], check=True)
    data = plistlib.loads(parsed.read_bytes())
    objects = data["objects"]
    root = objects[data["rootObject"]]
    app_id = next(key for key, value in objects.items()
                  if value.get("isa") == "PBXNativeTarget" and value.get("name") == "PourPaint")
    ids = {name: f"F00000000000000000000{i:03X}" for i, name in enumerate([
        "target", "source", "build", "product", "sources", "frameworks", "resources",
        "debug", "release", "configs", "proxy", "dependency"], 1)}
    if any(key in objects for key in ids.values()):
        raise RuntimeError("UI target IDs collide with existing project")
    def put(identifier, **value):
        objects[ids[identifier]] = value
    put("source", isa="PBXFileReference", lastKnownFileType="sourcecode.swift",
        path="tests/GameplayUITests.swift", sourceTree="SOURCE_ROOT")
    put("build", isa="PBXBuildFile", fileRef=ids["source"])
    put("product", isa="PBXFileReference", explicitFileType="wrapper.cfbundle",
        path="PourPaintUITests.xctest", sourceTree="BUILT_PRODUCTS_DIR")
    for name, kind, files in [("sources", "PBXSourcesBuildPhase", [ids["build"]]),
                              ("frameworks", "PBXFrameworksBuildPhase", []),
                              ("resources", "PBXResourcesBuildPhase", [])]:
        put(name, isa=kind, buildActionMask="2147483647", files=files, runOnlyForDeploymentPostprocessing="0")
    for mode in ["Debug", "Release"]:
        put(mode.lower(), isa="XCBuildConfiguration", name=mode, buildSettings={
            "PRODUCT_BUNDLE_IDENTIFIER": "app.pourpaint.game.uitests",
            "PRODUCT_NAME": "$(TARGET_NAME)", "GENERATE_INFOPLIST_FILE": "YES",
            "SDKROOT": "iphoneos", "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
            "SWIFT_VERSION": "5.0", "TARGETED_DEVICE_FAMILY": "1,2",
            "TEST_TARGET_NAME": "PourPaint", "CODE_SIGNING_ALLOWED": "NO"})
    put("configs", isa="XCConfigurationList", buildConfigurations=[ids["debug"], ids["release"]],
        defaultConfigurationIsVisible="0", defaultConfigurationName="Debug")
    put("proxy", isa="PBXContainerItemProxy", containerPortal=data["rootObject"],
        proxyType="1", remoteGlobalIDString=app_id, remoteInfo="PourPaint")
    put("dependency", isa="PBXTargetDependency", target=app_id, targetProxy=ids["proxy"])
    put("target", isa="PBXNativeTarget", buildConfigurationList=ids["configs"],
        buildPhases=[ids["sources"], ids["frameworks"], ids["resources"]], buildRules=[],
        dependencies=[ids["dependency"]], name="PourPaintUITests", productName="PourPaintUITests",
        productReference=ids["product"], productType="com.apple.product-type.bundle.ui-testing")
    root["targets"].append(ids["target"])
    objects[root["mainGroup"]]["children"].append(ids["source"])
    objects[root["productRefGroup"]]["children"].append(ids["product"])
    project.write_bytes(plistlib.dumps(data, sort_keys=False))
    schemes = Path("PourPaint.xcodeproj/xcshareddata/xcschemes")
    schemes.mkdir(parents=True, exist_ok=True)
    def reference(identifier, name):
        return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{identifier}" '
                f'BuildableName="{name}" BlueprintName="{name.split(".")[0]}" '
                'ReferencedContainer="container:PourPaint.xcodeproj"/>')
    app = reference(app_id, "PourPaint.app")
    test = reference(ids["target"], "PourPaintUITests.xctest")
    (schemes / "PourPaintUITests.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="NO" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{app}</BuildActionEntry>
<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{test}</BuildActionEntry>
</BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
<Testables><TestableReference skipped="NO">{test}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app}</BuildableProductRunnable></LaunchAction>
</Scheme>''', encoding="utf-8")


if __name__ == "__main__":
    main()
