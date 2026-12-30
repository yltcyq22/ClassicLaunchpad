import Foundation

// Only switch the selected app shortcut. Leave all other tiles and Dock settings as they are.
typealias Tile = [String:Any]
func stop(_ text:String) -> Never {
    FileHandle.standardError.write(Data((text+"\n").utf8))
    exit(1)
}
let system = "/System/Applications/Apps.app"
let classic = "/Applications/启动台.app"
let reverse = CommandLine.arguments.contains("--restore")
let from = reverse ? classic : system, to = reverse ? system : classic
let destination = URL(fileURLWithPath:to,isDirectory:true)
let label = reverse ? "App" : "启动台"
guard let targetID = Bundle(url:destination)?.bundleIdentifier,
      targetID == (reverse ? "com.apple.apps.launcher" : "local.cyq.ClassicLaunchpad") else { stop("找不到预期的应用，未更改 Dock。") }
let domain = "com.apple.dock" as CFString
let key = "persistent-apps" as CFString
func readTiles() -> [Tile] {
    CFPreferencesAppSynchronize(domain)
    guard let current = CFPreferencesCopyAppValue(key,domain) as? [Tile] else { stop("读取 Dock 失败。") }
    return current
}
func path(_ tile:Tile) -> String {
    guard let data = tile["tile-data"] as? Tile, let file = data["file-data"] as? Tile,
          let raw = file["_CFURLString"] as? String, let url = URL(string:raw) else { return "" }
    return url.path
}
let current = readTiles()
let paths = current.map(path)
if CommandLine.arguments.contains("--list") { print(paths); exit(0) }
guard paths.filter({$0==from}).count==1, !paths.contains(to), let i = paths.firstIndex(of:from) else {
    stop("未找到唯一的源快捷方式，或目标已在 Dock 中。Dock 未更改。")
}
let bookmark = try destination.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
var stale = false
let resolved = try URL(resolvingBookmarkData:bookmark,options:[.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale)
guard !stale, resolved.standardizedFileURL.path == destination.standardizedFileURL.path else { stop("无法验证快捷方式。") }
var changed = current
let data: Tile = [
    "book":bookmark, "bundle-identifier":targetID, "dock-extra":0, "file-label":label, "file-type":169, "is-beta":0,
    "file-data":["_CFURLString":destination.absoluteString,"_CFURLStringType":15]
]
let newID = Int.random(in:1...2147483646)
changed[i] = ["tile-type":"file-tile","tile-data":data,"GUID":newID]
if let j = CommandLine.arguments.firstIndex(of:"--backup"), CommandLine.arguments.indices.contains(j+1) {
    let raw = try PropertyListSerialization.data(fromPropertyList:current,format:.binary,options:0)
    try raw.write(to:URL(fileURLWithPath:CommandLine.arguments[j+1]),options:.withoutOverwriting)
}
guard (readTiles() as NSArray).isEqual(to:current) else { stop("Dock 刚才发生了变化，请重试。") }
CFPreferencesSetAppValue(key,changed as CFArray,domain)
guard CFPreferencesAppSynchronize(domain), readTiles().map(path) == changed.map(path) else { stop("Dock 写入校验失败。") }
print("已将第 \(i+1) 个固定快捷方式换成“\(label)”。其余 \(current.count-1) 项未改动。")
