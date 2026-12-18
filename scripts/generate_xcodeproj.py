"""產生 台灣股市每日戰略系統.xcodeproj（Xcode 15 相容，objectVersion 56）"""
import hashlib, os, sys
ROOT = sys.argv[1]
NAME = "台灣股市每日戰略系統"
MODULE = "TWStockStrategy"
BUNDLE = "com.bonzewu.TWStockStrategy"

def uid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()

def q(s):
    return '"' + s.replace('"', '\\"') + '"'

def files_in(sub, ext):
    base = os.path.join(ROOT, sub)
    out = []
    for dp, dn, fn in os.walk(base):
        dn[:] = sorted(d for d in dn if not d.endswith(".xcassets"))
        for f in sorted(fn):
            if f.endswith(ext):
                out.append(os.path.relpath(os.path.join(dp, f), base))
    return out

app_sources = files_in(NAME, ".swift")
test_sources = files_in(NAME + "Tests", ".swift")
ui_sources = files_in(NAME + "UITests", ".swift")

objs = {}
def add(i, body): objs[i] = body

# 產品
P_APP, P_TEST, P_UI = uid("prod", "app"), uid("prod", "test"), uid("prod", "ui")
add(P_APP, f'{{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {q(NAME + ".app")}; sourceTree = BUILT_PRODUCTS_DIR; }}')
add(P_TEST, f'{{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = {q(MODULE + "Tests.xctest")}; sourceTree = BUILT_PRODUCTS_DIR; }}')
add(P_UI, f'{{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = {q(MODULE + "UITests.xctest")}; sourceTree = BUILT_PRODUCTS_DIR; }}')

def build_group(top, rel_files, extra_children=()):
    """依子資料夾建立群組樹，回傳 (group id, [(file ref, build file id)])"""
    tree = {}
    for f in rel_files:
        node = tree
        parts = f.split("/")
        for p in parts[:-1]:
            node = node.setdefault(p, {})
        node.setdefault("__files__", []).append(f)
    refs = []
    def make(node, path_parts):
        gid = uid("group", top, *path_parts)
        children = []
        for d in sorted(k for k in node if k != "__files__"):
            children.append(make(node[d], path_parts + [d]))
        for f in node.get("__files__", []):
            fid = uid("file", top, f)
            bid = uid("build", top, f)
            add(fid, f'{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {q(os.path.basename(f))}; sourceTree = "<group>"; }}')
            add(bid, f'{{isa = PBXBuildFile; fileRef = {fid}; }}')
            refs.append((fid, bid))
            children.append(fid)
        if not path_parts:
            children += list(extra_children)
        name = path_parts[-1] if path_parts else top
        add(gid, '{isa = PBXGroup; children = (' + ", ".join(children) + f'); path = {q(name)}; sourceTree = "<group>"; }}')
        return gid
    return make(tree, []), refs

ASSETS = uid("file", "assets"); ASSETS_B = uid("build", "assets")
ENT = uid("file", "entitlements")
add(ASSETS, '{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }')
add(ASSETS_B, f'{{isa = PBXBuildFile; fileRef = {ASSETS}; }}')
add(ENT, f'{{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = {q(NAME + ".entitlements")}; sourceTree = "<group>"; }}')

G_APP, app_refs = build_group(NAME, app_sources, [ASSETS, ENT])
G_TEST, test_refs = build_group(NAME + "Tests", test_sources)
G_UI, ui_refs = build_group(NAME + "UITests", ui_sources)

G_PRODUCTS = uid("group", "products")
add(G_PRODUCTS, '{isa = PBXGroup; children = (' + f'{P_APP}, {P_TEST}, {P_UI}' + '); name = Products; sourceTree = "<group>"; }')
G_MAIN = uid("group", "main")
add(G_MAIN, '{isa = PBXGroup; children = (' + f'{G_APP}, {G_TEST}, {G_UI}, {G_PRODUCTS}' + '); sourceTree = "<group>"; }')

def phases(key, refs, resources=()):
    src, fw, res = uid("phase", key, "src"), uid("phase", key, "fw"), uid("phase", key, "res")
    add(src, '{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ", ".join(b for _, b in refs) + '); runOnlyForDeploymentPostprocessing = 0; }')
    add(fw, '{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }')
    add(res, '{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (' + ", ".join(resources) + '); runOnlyForDeploymentPostprocessing = 0; }')
    return [src, fw, res]

def config_list(key, debug, release):
    d, r, l = uid("cfg", key, "d"), uid("cfg", key, "r"), uid("cfglist", key)
    def body(settings, name):
        s = "".join(f"\n\t\t\t\t{k} = {v};" for k, v in sorted(settings.items()))
        return f'{{isa = XCBuildConfiguration; buildSettings = {{{s}\n\t\t\t}}; name = {name}; }}'
    add(d, body(debug, "Debug"))
    add(r, body(release, "Release"))
    add(l, f'{{isa = XCConfigurationList; buildConfigurations = ({d}, {r}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
    return l

common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
    "COPY_PHASE_STRIP": "NO", "ENABLE_STRICT_OBJC_MSGSEND": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "MACOSX_DEPLOYMENT_TARGET": "13.0", "SDKROOT": "macosx", "SWIFT_VERSION": "5.0",
    "MTL_FAST_MATH": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
}
proj_debug = dict(common, **{"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
    "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"DEBUG $(inherited)"', "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
    "GCC_PREPROCESSOR_DEFINITIONS": '("DEBUG=1", "$(inherited)")', "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE"})
proj_release = dict(common, **{"DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"', "ENABLE_NS_ASSERTIONS": "NO",
    "SWIFT_COMPILATION_MODE": "wholemodule", "MTL_ENABLE_DEBUG_INFO": "NO"})
PROJ_CFG = config_list("project", proj_debug, proj_release)

app_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": q(f"{NAME}/{NAME}.entitlements"), "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"',
    "COMBINE_HIDPI_IMAGES": "YES", "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0", "ENABLE_HARDENED_RUNTIME": "YES",
    "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_KEY_CFBundleDisplayName": q(NAME),
    "INFOPLIST_KEY_LSApplicationCategoryType": '"public.app-category.finance"',
    "INFOPLIST_KEY_NSHumanReadableCopyright": q("© 2026 bonzewu"),
    "LD_RUNPATH_SEARCH_PATHS": '("$(inherited)", "@executable_path/../Frameworks")',
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE, "PRODUCT_NAME": q(NAME), "PRODUCT_MODULE_NAME": MODULE,
    "SWIFT_EMIT_LOC_STRINGS": "YES",
}
# Debug 關閉 Hardened Runtime，讓 ad-hoc 簽章的測試套件可被載入；Release 保留
APP_CFG = config_list("app", dict(app_settings, ENABLE_HARDENED_RUNTIME="NO"), app_settings)
test_settings = {
    "BUNDLE_LOADER": '"$(TEST_HOST)"', "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"',
    "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0", "GENERATE_INFOPLIST_FILE": "YES",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE + "Tests", "PRODUCT_NAME": '"$(TARGET_NAME)"', "SWIFT_EMIT_LOC_STRINGS": "NO",
    "TEST_HOST": q(f"$(BUILT_PRODUCTS_DIR)/{NAME}.app/Contents/MacOS/{NAME}"),
}
TEST_CFG = config_list("test", test_settings, test_settings)
ui_settings = {
    "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": '"-"', "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0",
    "GENERATE_INFOPLIST_FILE": "YES", "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE + "UITests", "PRODUCT_NAME": '"$(TARGET_NAME)"',
    "SWIFT_EMIT_LOC_STRINGS": "NO", "TEST_TARGET_NAME": q(NAME),
}
UI_CFG = config_list("ui", ui_settings, ui_settings)

T_APP, T_TEST, T_UI = uid("target", "app"), uid("target", "test"), uid("target", "ui")
PROJECT = uid("project")
def dep(key, target):
    proxy, d = uid("proxy", key), uid("dep", key)
    add(proxy, f'{{isa = PBXContainerItemProxy; containerPortal = {PROJECT}; proxyType = 1; remoteGlobalIDString = {T_APP}; remoteInfo = {q(NAME)}; }}')
    add(d, f'{{isa = PBXTargetDependency; target = {T_APP}; targetProxy = {proxy}; }}')
    return d

def target(tid, name, cfg, ph, deps, product, ptype):
    add(tid, f'{{isa = PBXNativeTarget; buildConfigurationList = {cfg}; buildPhases = ({", ".join(ph)}); buildRules = (); '
             f'dependencies = ({", ".join(deps)}); name = {q(name)}; productName = {q(name)}; productReference = {product}; productType = "{ptype}"; }}')

target(T_APP, NAME, APP_CFG, phases("app", app_refs, [ASSETS_B]), [], P_APP, "com.apple.product-type.application")
target(T_TEST, MODULE + "Tests", TEST_CFG, phases("test", test_refs), [dep("test", T_TEST)], P_TEST, "com.apple.product-type.bundle.unit-test")
target(T_UI, MODULE + "UITests", UI_CFG, phases("ui", ui_refs), [dep("ui", T_UI)], P_UI, "com.apple.product-type.bundle.ui-testing")

add(PROJECT, f'{{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1500; LastUpgradeCheck = 1500; '
             f'TargetAttributes = {{{T_APP} = {{CreatedOnToolsVersion = 15.0; }}; {T_TEST} = {{CreatedOnToolsVersion = 15.0; TestTargetID = {T_APP}; }}; {T_UI} = {{CreatedOnToolsVersion = 15.0; TestTargetID = {T_APP}; }}; }}; }}; '
             f'buildConfigurationList = {PROJ_CFG}; compatibilityVersion = "Xcode 14.0"; developmentRegion = "zh-Hant"; hasScannedForEncodings = 0; '
             f'knownRegions = ("zh-Hant", en, Base); mainGroup = {G_MAIN}; productRefGroup = {G_PRODUCTS}; projectDirPath = ""; projectRoot = ""; '
             f'targets = ({T_APP}, {T_TEST}, {T_UI}); }}')

lines = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {"]
for k in sorted(objs):
    lines.append(f"\t\t{k} = {objs[k]};")
lines += ["\t};", f"\trootObject = {PROJECT};", "}", ""]
proj_dir = os.path.join(ROOT, NAME + ".xcodeproj")
os.makedirs(os.path.join(proj_dir, "xcshareddata", "xcschemes"), exist_ok=True)
open(os.path.join(proj_dir, "project.pbxproj"), "w", encoding="utf-8").write("\n".join(lines))

def ref(tid, bp, name):
    return (f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{tid}" '
            f'BuildableName = "{bp}" BlueprintName = "{name}" ReferencedContainer = "container:{NAME}.xcodeproj"></BuildableReference>')
app_ref = ref(T_APP, NAME + ".app", NAME)
scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {app_ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            {ref(T_TEST, MODULE + "Tests.xctest", MODULE + "Tests")}
         </TestableReference>
         <TestableReference skipped = "NO">
            {ref(T_UI, MODULE + "UITests.xctest", MODULE + "UITests")}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
'''
open(os.path.join(proj_dir, "xcshareddata", "xcschemes", NAME + ".xcscheme"), "w", encoding="utf-8").write(scheme)
print("app", len(app_sources), "tests", len(test_sources), "ui", len(ui_sources))
