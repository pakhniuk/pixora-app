#!/usr/bin/env python3
"""Generate Pixora's dependency-free Xcode project using only Python stdlib."""
from pathlib import Path
import hashlib, json
root = Path(__file__).resolve().parents[1] / 'ios'
objects = {}
def ident(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def obj(name, value):
    key = ident(name); objects[key] = value; return key
def group(name, children, path=None):
    value = {'isa': 'PBXGroup', 'children': children, 'sourceTree': '<group>'}
    if path: value['path'] = path
    else: value['name'] = name
    return obj(name, value)
def file(name, path, kind, tree='<group>'):
    return obj(name, {'isa': 'PBXFileReference', 'lastKnownFileType': kind, 'path': path, 'sourceTree': tree})
def build(name, reference): return obj(name, {'isa': 'PBXBuildFile', 'fileRef': reference})
def phase(name, kind, files): return obj(name, {'isa': kind, 'buildActionMask': 2147483647, 'files': files, 'runOnlyForDeploymentPostprocessing': 0})
def configs(name, settings):
    ids = []
    for mode in ['Debug', 'Release']:
        values = dict(settings)
        values.update({'SWIFT_OPTIMIZATION_LEVEL': '-Onone' if mode == 'Debug' else '-O'})
        if mode == 'Debug': values.update({'ENABLE_TESTABILITY': 'YES', 'SWIFT_ACTIVE_COMPILATION_CONDITIONS': 'DEBUG', 'ONLY_ACTIVE_ARCH': 'YES'})
        ids.append(obj(name + mode, {'isa': 'XCBuildConfiguration', 'buildSettings': values, 'name': mode}))
    return obj(name + 'ConfigList', {'isa': 'XCConfigurationList', 'buildConfigurations': ids, 'defaultConfigurationIsVisible': 0, 'defaultConfigurationName': 'Release'})
swift = sorted((root / 'Pixora').glob('*.swift'))
sources = [file(p.name, p.name, 'sourcecode.swift') for p in swift]
assets = file('Assets', 'Assets.xcassets', 'folder.assetcatalog')
demo = [file('Demo' + p.name, 'Demo/' + p.name, 'image.jpeg') for p in sorted((root / 'Pixora/Demo').glob('*.jpg'))]
info = file('Info', 'Info.plist', 'text.plist.xml')
# Apple requires the reasons for UserDefaults and what the beta's usage numbers collect.
privacy = file('Privacy', 'PrivacyInfo.xcprivacy', 'text.xml')
app_group = group('PixoraFiles', sources + [assets, info, privacy] + demo, 'Pixora')
test_file = file('TestSwift', 'PixoraUITests.swift', 'sourcecode.swift')
test_group = group('Tests', [test_file], 'PixoraUITests')
app_product = file('AppProduct', 'Pixora.app', 'wrapper.application', 'BUILT_PRODUCTS_DIR')
test_product = file('TestProduct', 'PixoraUITests.xctest', 'wrapper.cfbundle', 'BUILT_PRODUCTS_DIR')
unit_swift = sorted((root / 'PixoraTests').glob('*.swift'))
unit_sources = [file('Unit' + p.name, p.name, 'sourcecode.swift') for p in unit_swift]
unit_group = group('UnitTests', unit_sources, 'PixoraTests')
unit_product = file('UnitProduct', 'PixoraTests.xctest', 'wrapper.cfbundle', 'BUILT_PRODUCTS_DIR')
products = group('Products', [app_product, test_product, unit_product])
main = group('Main', [app_group, test_group, unit_group, products])
base = {'SDKROOT': 'iphoneos', 'IPHONEOS_DEPLOYMENT_TARGET': '18.0', 'SWIFT_VERSION': '5.0', 'CLANG_ENABLE_MODULES': 'YES', 'TARGETED_DEVICE_FAMILY': '1', 'CODE_SIGN_STYLE': 'Automatic', 'ENABLE_USER_SCRIPT_SANDBOXING': 'YES'}
# GRDB wraps the SQLite library built into iOS; it holds the scan index.
grdb_package = obj('GRDBPackage', {'isa': 'XCRemoteSwiftPackageReference', 'repositoryURL': 'https://github.com/groue/GRDB.swift', 'requirement': {'kind': 'upToNextMajorVersion', 'minimumVersion': '7.12.1'}})
grdb_product = obj('GRDBProduct', {'isa': 'XCSwiftPackageProductDependency', 'package': grdb_package, 'productName': 'GRDB'})
grdb_build = obj('GRDBBuild', {'isa': 'PBXBuildFile', 'productRef': grdb_product})
# TelemetryDeck receives the beta's usage numbers, only with the person's consent (UsageStats.swift).
telemetry_package = obj('TelemetryPackage', {'isa': 'XCRemoteSwiftPackageReference', 'repositoryURL': 'https://github.com/TelemetryDeck/SwiftSDK', 'requirement': {'kind': 'upToNextMajorVersion', 'minimumVersion': '2.0.0'}})
telemetry_product = obj('TelemetryProduct', {'isa': 'XCSwiftPackageProductDependency', 'package': telemetry_package, 'productName': 'TelemetryDeck'})
telemetry_build = obj('TelemetryBuild', {'isa': 'PBXBuildFile', 'productRef': telemetry_product})
app_settings = dict(base, PRODUCT_BUNDLE_IDENTIFIER='com.pixoraapp.pixora', PRODUCT_NAME='Pixora', INFOPLIST_FILE='Pixora/Info.plist', TELEMETRYDECK_APP_ID='C7F06094-526E-41A8-993F-906AD7079A62', TELEMETRYDECK_NAMESPACE='com.pixoraapp',
    # The version people see, and the build number App Store Connect needs to be new for every upload:
    # scripts/archive-testflight.sh passes a timestamp, so these stay as they are in the repository.
    MARKETING_VERSION='0.1.0', CURRENT_PROJECT_VERSION='1',
    # Shown as Privacy Policy in Settings once set; empty hides the row. Set it to the published policy.
    PRIVACY_POLICY_URL='',
    ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon', ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME='AccentColor',
    # PhotosUI only adds methods to PHPhotoLibrary, which Swift does not link on its own; without this
    # the limited-library picker crashes with an unrecognized selector.
    OTHER_LDFLAGS=['$(inherited)', '-framework', 'PhotosUI'])
app = obj('AppTarget', {'isa': 'PBXNativeTarget', 'buildConfigurationList': configs('App', app_settings), 'buildPhases': [phase('AppSources', 'PBXSourcesBuildPhase', [build('Source'+p.name, r) for p, r in zip(swift, sources)]), phase('Frameworks', 'PBXFrameworksBuildPhase', [grdb_build, telemetry_build]), phase('Resources', 'PBXResourcesBuildPhase', [build('Resource'+r, r) for r in [assets, privacy]+demo])], 'buildRules': [], 'dependencies': [], 'packageProductDependencies': [grdb_product, telemetry_product], 'name': 'Pixora', 'productName': 'Pixora', 'productReference': app_product, 'productType': 'com.apple.product-type.application'})
project_id = ident('Project')
proxy = obj('Proxy', {'isa': 'PBXContainerItemProxy', 'containerPortal': project_id, 'proxyType': 1, 'remoteGlobalIDString': app, 'remoteInfo': 'Pixora'})
dependency = obj('TestDependency', {'isa': 'PBXTargetDependency', 'target': app, 'targetProxy': proxy})
test_settings = dict(base, PRODUCT_BUNDLE_IDENTIFIER='com.pixoraapp.pixora.uitests', PRODUCT_NAME='$(TARGET_NAME)', GENERATE_INFOPLIST_FILE='YES', TEST_TARGET_NAME='Pixora')
tests = obj('TestTarget', {'isa': 'PBXNativeTarget', 'buildConfigurationList': configs('Tests', test_settings), 'buildPhases': [phase('TestSources', 'PBXSourcesBuildPhase', [build('TestBuild', test_file)]), phase('TestFrameworks', 'PBXFrameworksBuildPhase', []), phase('TestResources', 'PBXResourcesBuildPhase', [])], 'buildRules': [], 'dependencies': [dependency], 'name': 'PixoraUITests', 'productName': 'PixoraUITests', 'productReference': test_product, 'productType': 'com.apple.product-type.bundle.ui-testing'})
unit_proxy = obj('UnitProxy', {'isa': 'PBXContainerItemProxy', 'containerPortal': project_id, 'proxyType': 1, 'remoteGlobalIDString': app, 'remoteInfo': 'Pixora'})
unit_dependency = obj('UnitDependency', {'isa': 'PBXTargetDependency', 'target': app, 'targetProxy': unit_proxy})
unit_settings = dict(base, PRODUCT_BUNDLE_IDENTIFIER='com.pixoraapp.pixora.unittests', PRODUCT_NAME='$(TARGET_NAME)', GENERATE_INFOPLIST_FILE='YES', TEST_HOST='$(BUILT_PRODUCTS_DIR)/Pixora.app/Pixora', BUNDLE_LOADER='$(TEST_HOST)')
unit_tests = obj('UnitTarget', {'isa': 'PBXNativeTarget', 'buildConfigurationList': configs('UnitConfig', unit_settings), 'buildPhases': [phase('UnitSources', 'PBXSourcesBuildPhase', [build('UnitBuild' + p.name, r) for p, r in zip(unit_swift, unit_sources)]), phase('UnitFrameworks', 'PBXFrameworksBuildPhase', []), phase('UnitResources', 'PBXResourcesBuildPhase', [])], 'buildRules': [], 'dependencies': [unit_dependency], 'name': 'PixoraTests', 'productName': 'PixoraTests', 'productReference': unit_product, 'productType': 'com.apple.product-type.bundle.unit-test'})
obj('Project', {'isa': 'PBXProject', 'attributes': {'LastUpgradeCheck': '2630', 'TargetAttributes': {app: {'CreatedOnToolsVersion': '26.3'}, tests: {'CreatedOnToolsVersion': '26.3', 'TestTargetID': app}, unit_tests: {'CreatedOnToolsVersion': '26.3', 'TestTargetID': app}}}, 'buildConfigurationList': configs('Project', base), 'compatibilityVersion': 'Xcode 14.0', 'developmentRegion': 'en', 'knownRegions': ['en', 'Base'], 'mainGroup': main, 'productRefGroup': products, 'projectDirPath': '', 'projectRoot': '', 'packageReferences': [grdb_package, telemetry_package], 'targets': [app, tests, unit_tests]})
project = root / 'Pixora.xcodeproj'; project.mkdir(exist_ok=True)
# Xcode accepts the JSON property-list representation without requiring XcodeGen.
(project / 'project.pbxproj').write_text(json.dumps({'archiveVersion': '1', 'classes': {}, 'objectVersion': '56', 'objects': objects, 'rootObject': project_id}, indent=2) + '\n')
schemes = project / 'xcshareddata/xcschemes'; schemes.mkdir(parents=True, exist_ok=True)
def ref(target, name, product): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{product}" BlueprintName="{name}" ReferencedContainer="container:Pixora.xcodeproj"/>'
(schemes / 'Pixora.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2630" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref(app, 'Pixora', 'Pixora.app')}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{ref(unit_tests, 'PixoraTests', 'PixoraTests.xctest')}</TestableReference><TestableReference skipped="NO">{ref(tests, 'PixoraUITests', 'PixoraUITests.xctest')}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref(app, 'Pixora', 'Pixora.app')}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref(app, 'Pixora', 'Pixora.app')}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print(project)
