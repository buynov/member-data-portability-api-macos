import AppKit
import MemberDataCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public static let shared = AppDelegate()
    let model = AppModel()
    var windowController: MainWindowController?
    private var markdownItem: NSMenuItem?
    private var jsonItem: NSMenuItem?
    private var yamlItem: NSMenuItem?
    private var fetchItem: NSMenuItem?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let controller = MainWindowController(model: model)
        windowController = controller
        model.onChange = { [weak self] in
            await self?.windowController?.refresh()
            self?.updateMenu()
        }
        controller.showWindow(nil)
        model.onLaunch()
        updateMenu()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func installMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "About LinkedIn Member Data", action: #selector(showAbout(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit LinkedIn Member Data", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let dataItem = NSMenuItem()
        main.addItem(dataItem)
        let dataMenu = NSMenu(title: "Data")
        dataItem.submenu = dataMenu
        let token = menuItem("Access Token…", action: #selector(showToken(_:)), key: "")
        let fetch = menuItem("Fetch", action: #selector(fetch(_:)), key: "r")
        let markdown = menuItem("Export Markdown…", action: #selector(exportMarkdown(_:)), key: "")
        let json = menuItem("Export JSON…", action: #selector(exportJSON(_:)), key: "e")
        let yaml = menuItem("Export YAML…", action: #selector(exportYAML(_:)), key: "")
        dataMenu.addItem(token)
        dataMenu.addItem(fetch)
        dataMenu.addItem(.separator())
        dataMenu.addItem(markdown)
        dataMenu.addItem(json)
        dataMenu.addItem(yaml)
        fetchItem = fetch
        markdownItem = markdown
        jsonItem = json
        yamlItem = yaml

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.zoom(_:)), keyEquivalent: ""))
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = main
    }

    private func menuItem(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func updateMenu() {
        let canExport = model.exportRecordCount > 0
        fetchItem?.title = model.isFetching ? "Stop" : "Fetch"
        markdownItem?.isEnabled = canExport
        jsonItem?.isEnabled = canExport
        yamlItem?.isEnabled = canExport
    }

    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "LinkedIn Member Data",
            .applicationVersion: "1.0",
        ])
    }

    @objc func showToken(_ sender: Any?) { windowController?.showTokenSheet() }
    @objc func fetch(_ sender: Any?) {
        if model.isFetching {
            model.stopFetching()
        } else {
            model.fetchAll()
        }
    }
    @objc func exportMarkdown(_ sender: Any?) { model.export(.markdown) }
    @objc func exportJSON(_ sender: Any?) { model.export(.json) }
    @objc func exportYAML(_ sender: Any?) { model.export(.yaml) }
}
