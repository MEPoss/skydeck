// Controllo della logica delle cartelle:
// swiftc Sources/Skydeck/Layout.swift Tests/layout_check.swift -o /tmp/layout_check && /tmp/layout_check
@main
struct Check {
    static func main() {
        let start = Layout.sync([], installed: ["a", "b", "c"])
        precondition(start.map(\.id) == ["a", "b", "c"])
        let one = Layout.combine(start, app: "c", onto: "a", newID: "F")
        precondition(one.map(\.id) == ["F", "b"] && one[0].folder!.apps == ["a", "c"])
        let two = Layout.combine(one, app: "b", onto: "F")
        precondition(two.count == 1 && two[0].folder!.apps == ["a", "c", "b"])
        precondition(Layout.combine(two, app: "a", onto: "F") == two, "app already inside")
        precondition(Layout.combine(start, app: "a", onto: "a") == start)
        let out = Layout.remove(two, app: "c", from: "F")
        precondition(out.map(\.id) == ["F", "c"])
        let dissolved = Layout.remove(out, app: "a", from: "F")
        precondition(dissolved.map(\.id) == ["b", "a", "c"])
        let synced = Layout.sync(one, installed: ["a", "d"])
        precondition(synced.map(\.id) == ["F", "d"] && synced[0].folder!.apps == ["a"])
        let abc = start
        precondition(Layout.move(abc, "c", next: "a", after: false).map(\.id) == ["c", "a", "b"])
        precondition(Layout.move(abc, "a", next: "b", after: true).map(\.id) == ["b", "a", "c"])
        precondition(Layout.move(abc, "a", next: "a", after: true) == abc)
        precondition(Layout.move(abc, "x", next: "a", after: true) == abc, "unknown id")
        precondition(Layout.move(one, "F", next: "b", after: true).map(\.id) == ["b", "F"], "folders move too")
        let both = Layout.combine(start, apps: ["b", "c"], onto: "a", newID: "G")
        precondition(both.map(\.id) == ["G"] && both[0].folder!.apps == ["a", "b", "c"], "group onto app")
        let into = Layout.combine(one, apps: ["b"], onto: "F")
        precondition(into[0].folder!.apps == ["a", "c", "b"], "group into folder")
        precondition(Layout.move(abc, ids: ["a", "b"], next: "c", after: true).map(\.id) == ["c", "a", "b"])
        precondition(Layout.move(abc, ids: ["a", "b"], next: "a", after: true) == abc)
        precondition(Layout.ungroup(one, "F").map(\.id) == ["a", "c", "b"], "ungroup in place")
        let c = "public.app-category."
        precondition(Layout.folderName(categories: [c + "utilities", c + "music", c + "music"]) == "Music")
        precondition(Layout.folderName(categories: [c + "developer-tools", c + "music"]) == "Developer Tools", "tie")
        precondition(Layout.folderName(categories: [nil, c + "puzzle-games"]) == "Games")
        precondition(Layout.folderName(categories: [c + "graphics-design"]) == "Graphics & Design")
        precondition(Layout.folderName(categories: [nil, ""]) == "Folder")
        print("ok")
    }
}
