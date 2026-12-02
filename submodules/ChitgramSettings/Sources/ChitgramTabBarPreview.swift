import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AppBundle
import ChitgramCore

// Chitgram: the bottom bar as it will look, at the top of Settings ▸ Chitgram ▸ Tab bar (Android
// `TabBarSettings.PreviewView`): the tabs that are on, in their order, with the icons of the bar itself, the names as
// the "Labels" choice shows them, the tab the app opens on drawn as the selected one, and the search button beside
// them. It follows every change on the screen at once.
//
// A tab is also moved here: touch and hold it, then drag it along the bar (Android drags the rows of its list).

/// What the preview draws.
struct ChitgramTabBarPreviewModel: Equatable {
    /// The tabs on the bar, left to right (`ChitgramTabs` ids).
    var tabs: [Int]
    var titles: [Int: String]
    /// Drawn as the selected tab: the one the app opens on.
    var selectedTab: Int
    /// `ChitgramTabs.labels…`
    var labelsMode: Int
    /// `ChitgramTabs.style…`
    var selectedStyle: Int
}

/// The sizes of the real bar (TabBarComponent, TabBarItemsLayout).
private let chitgramTabBarPreviewBarHeight: CGFloat = 64.0
private let chitgramTabBarPreviewInnerInset: CGFloat = 4.0
private let chitgramTabBarPreviewItemHeight: CGFloat = 56.0
private let chitgramTabBarPreviewSearchSpacing: CGFloat = 8.0
private let chitgramTabBarPreviewHeight: CGFloat = 76.0

/// The icon the bar itself shows for the tab.
private func chitgramTabBarPreviewIcon(_ tab: Int) -> UIImage? {
    let name: String
    let fallback: String
    switch tab {
    case ChitgramTabs.contacts:
        name = "Chat List/Tabs/IconContacts"
        fallback = "person.crop.circle.fill"
    case ChitgramTabs.calls:
        name = "Chat List/Tabs/IconCalls"
        fallback = "phone.fill"
    case ChitgramTabs.settings:
        name = "Chat List/Tabs/IconSettings"
        fallback = "gearshape.fill"
    default:
        name = "Chat List/Tabs/IconChats"
        fallback = "bubble.left.and.bubble.right.fill"
    }
    let image = UIImage(bundleImageName: name) ?? UIImage(systemName: fallback)
    return image?.withRenderingMode(.alwaysTemplate)
}

final class ChitgramTabBarPreviewItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let model: ChitgramTabBarPreviewModel
    let sectionId: ItemListSectionId
    /// The tabs on the bar in the order they were dragged into.
    let reorder: ([Int]) -> Void

    init(theme: PresentationTheme, model: ChitgramTabBarPreviewModel, sectionId: ItemListSectionId, reorder: @escaping ([Int]) -> Void) {
        self.theme = theme
        self.model = model
        self.sectionId = sectionId
        self.reorder = reorder
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = ChitgramTabBarPreviewItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? ChitgramTabBarPreviewItemNode else {
                assertionFailure()
                return
            }

            let makeLayout = nodeValue.asyncLayout()

            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

final class ChitgramTabBarPreviewItemNode: ListViewItemNode {
    // Made when the row is first applied: the node itself is created off the main thread.
    private var previewView: ChitgramTabBarPreviewView?

    init() {
        super.init(layerBacked: false)
    }

    func asyncLayout() -> (_ item: ChitgramTabBarPreviewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let contentSize = CGSize(width: params.width, height: chitgramTabBarPreviewHeight)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let sideInset = max(params.leftInset, params.rightInset) + 16.0

            return (layout, { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                let previewView: ChitgramTabBarPreviewView
                if let current = strongSelf.previewView {
                    previewView = current
                } else {
                    previewView = ChitgramTabBarPreviewView(frame: CGRect(origin: CGPoint(), size: contentSize))
                    strongSelf.previewView = previewView
                    strongSelf.view.addSubview(previewView)
                }
                previewView.reorder = item.reorder
                previewView.frame = CGRect(origin: CGPoint(), size: contentSize)
                previewView.update(theme: item.theme, model: item.model, sideInset: sideInset)
            })
        }
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}

/// One tab of the preview: the icon, the name under it and the background of the selected tab.
private final class ChitgramTabBarPreviewTabView: UIView {
    private let pillView: UIView
    private let iconView: UIImageView
    private let titleLabel: UILabel

    init(icon: UIImage?) {
        self.pillView = UIView()
        self.iconView = UIImageView(image: icon)
        self.titleLabel = UILabel()

        super.init(frame: CGRect())

        // Touches go to the bar, which carries the drag.
        self.isUserInteractionEnabled = false

        self.pillView.alpha = 0.0
        self.addSubview(self.pillView)

        self.iconView.contentMode = .center
        self.addSubview(self.iconView)

        self.titleLabel.font = Font.semibold(10.0)
        self.titleLabel.textAlignment = .center
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.addSubview(self.titleLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(size: CGSize, title: String, color: UIColor, showsTitle: Bool, pillColor: UIColor?) {
        self.pillView.frame = CGRect(origin: CGPoint(), size: size)
        self.pillView.layer.cornerRadius = size.height * 0.5
        if let pillColor {
            self.pillView.backgroundColor = pillColor
        }
        self.pillView.alpha = pillColor == nil ? 0.0 : 1.0

        self.iconView.tintColor = color
        self.titleLabel.textColor = color
        self.titleLabel.text = title

        // As the bar lays a tab out: the icon 8 pt from the top over the name, or centred when there is no name.
        let iconSize = self.iconView.image?.size ?? CGSize(width: 30.0, height: 30.0)
        let titleHeight: CGFloat = 12.0
        let iconY: CGFloat = showsTitle ? 8.0 : floor((size.height - iconSize.height) * 0.5)
        self.iconView.frame = CGRect(origin: CGPoint(x: floor((size.width - iconSize.width) * 0.5), y: iconY), size: iconSize)
        self.titleLabel.frame = CGRect(x: 2.0, y: size.height - 8.0 - titleHeight, width: max(0.0, size.width - 4.0), height: titleHeight)
        self.titleLabel.alpha = showsTitle ? 1.0 : 0.0
    }
}

final class ChitgramTabBarPreviewView: UIView {
    /// Called with the tabs of the bar in their new order when one has been dragged to another place.
    var reorder: (([Int]) -> Void)?

    private let barView: UIView
    private let searchView: UIView
    private let searchIconView: UIImageView
    private var tabViews: [Int: ChitgramTabBarPreviewTabView] = [:]

    private var theme: PresentationTheme?
    private var model: ChitgramTabBarPreviewModel?
    private var sideInset: CGFloat = 16.0

    /// The tabs as drawn: those of the model, or the order a drag has made so far.
    private var order: [Int] = []
    private var itemWidth: CGFloat = chitgramTabBarPreviewItemHeight
    private var draggedTab: Int?
    /// From the centre of the dragged tab to the finger, so the tab does not jump under it.
    private var dragTouchOffset: CGFloat = 0.0

    override init(frame: CGRect) {
        self.barView = UIView()
        self.searchView = UIView()
        self.searchIconView = UIImageView(image: UIImage(bundleImageName: "Navigation/Search")?.withRenderingMode(.alwaysTemplate))

        super.init(frame: frame)

        self.addSubview(self.barView)

        self.searchView.isUserInteractionEnabled = false
        self.searchIconView.contentMode = .center
        self.searchView.addSubview(self.searchIconView)
        self.addSubview(self.searchView)

        // A drag along the bar must not turn into the swipe back to Settings.
        self.barView.disablesInteractiveTransitionGestureRecognizer = true

        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(self.longPressGesture(_:)))
        recognizer.minimumPressDuration = 0.2
        self.barView.addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(theme: PresentationTheme, model: ChitgramTabBarPreviewModel, sideInset: CGFloat) {
        let animated = self.model != nil && self.model != model
        self.theme = theme
        self.model = model
        self.sideInset = sideInset
        if self.draggedTab == nil || Set(self.order) != Set(model.tabs) {
            // Not in the middle of a drag (a drop brings back the very order it made).
            self.endDragAppearance()
            self.order = model.tabs
        }
        self.applyLayout(animated: animated)
    }

    private func applyLayout(animated: Bool) {
        guard let theme = self.theme, let model = self.model else {
            return
        }

        let barHeight = chitgramTabBarPreviewBarHeight
        let innerInset = chitgramTabBarPreviewInnerInset
        let totalWidth = max(barHeight * 3.0, min(self.bounds.width - self.sideInset * 2.0, 430.0))
        let originX = floor((self.bounds.width - totalWidth) * 0.5)
        let originY = floor((self.bounds.height - barHeight) * 0.5)
        let tabsWidth = totalWidth - barHeight - chitgramTabBarPreviewSearchSpacing

        let backgroundColor = theme.list.itemBlocksBackgroundColor
        let borderColor = theme.list.itemBlocksSeparatorColor
        for view in [self.barView, self.searchView] {
            view.backgroundColor = backgroundColor
            view.layer.cornerRadius = barHeight * 0.5
            view.layer.borderWidth = UIScreenPixel
            view.layer.borderColor = borderColor.cgColor
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = theme.overallDarkAppearance ? 0.0 : 0.08
            view.layer.shadowRadius = 8.0
            view.layer.shadowOffset = CGSize(width: 0.0, height: 2.0)
        }
        self.barView.frame = CGRect(x: originX, y: originY, width: tabsWidth, height: barHeight)
        self.searchView.frame = CGRect(x: originX + tabsWidth + chitgramTabBarPreviewSearchSpacing, y: originY, width: barHeight, height: barHeight)
        self.searchIconView.frame = self.searchView.bounds
        self.searchIconView.tintColor = theme.chat.inputPanel.panelControlColor

        let itemWidth = floor((tabsWidth - innerInset * 2.0) / CGFloat(max(1, self.order.count)))
        self.itemWidth = itemWidth
        let itemSize = CGSize(width: itemWidth, height: chitgramTabBarPreviewItemHeight)

        let selectedColor = theme.rootController.tabBar.selectedTextColor
        let regularColor = theme.rootController.tabBar.textColor
        let pillColor = theme.overallDarkAppearance ? UIColor(white: 1.0, alpha: 0.12) : UIColor(white: 0.0, alpha: 0.08)

        for (index, tab) in self.order.enumerated() {
            let tabView: ChitgramTabBarPreviewTabView
            var animateTab = animated
            if let current = self.tabViews[tab] {
                tabView = current
            } else {
                tabView = ChitgramTabBarPreviewTabView(icon: chitgramTabBarPreviewIcon(tab))
                self.tabViews[tab] = tabView
                self.barView.addSubview(tabView)
                animateTab = false
                if animated {
                    tabView.alpha = 0.0
                    UIView.animate(withDuration: 0.25, animations: {
                        tabView.alpha = 1.0
                    })
                }
            }

            let isSelected = tab == model.selectedTab
            let showsTitle = model.labelsMode == ChitgramTabs.labelsAll || (model.labelsMode == ChitgramTabs.labelsSelected && isSelected)
            let showsPill = isSelected && model.selectedStyle == ChitgramTabs.styleBackground
            let center = CGPoint(x: innerInset + (CGFloat(index) + 0.5) * itemWidth, y: innerInset + itemSize.height * 0.5)
            let isDragged = tab == self.draggedTab
            let title = model.titles[tab] ?? ""
            let color = isSelected ? selectedColor : regularColor

            let updates: () -> Void = {
                // Bounds and centre, not the frame: the dragged tab is scaled. That tab stays under the finger.
                tabView.bounds = CGRect(origin: CGPoint(), size: itemSize)
                if !isDragged {
                    tabView.center = center
                }
                tabView.update(size: itemSize, title: title, color: color, showsTitle: showsTitle, pillColor: showsPill ? pillColor : nil)
            }
            if animateTab {
                UIView.animate(withDuration: 0.25, delay: 0.0, options: [.beginFromCurrentState, .curveEaseInOut], animations: updates, completion: nil)
            } else {
                updates()
            }
        }

        let removedTabs = self.tabViews.keys.filter { !self.order.contains($0) }
        for tab in removedTabs {
            self.tabViews[tab]?.removeFromSuperview()
            self.tabViews.removeValue(forKey: tab)
        }
    }

    private func endDragAppearance() {
        guard let tab = self.draggedTab else {
            return
        }
        self.draggedTab = nil
        if let tabView = self.tabViews[tab] {
            UIView.animate(withDuration: 0.2, delay: 0.0, options: [.beginFromCurrentState], animations: {
                tabView.transform = .identity
                tabView.alpha = 1.0
            }, completion: nil)
        }
    }

    @objc private func longPressGesture(_ recognizer: UILongPressGestureRecognizer) {
        let location = recognizer.location(in: self.barView)
        switch recognizer.state {
        case .began:
            guard self.order.count > 1 else {
                return
            }
            var pressedTab: Int?
            for tab in self.order {
                if let tabView = self.tabViews[tab], tabView.frame.contains(location) {
                    pressedTab = tab
                    break
                }
            }
            guard let tab = pressedTab, let tabView = self.tabViews[tab] else {
                return
            }
            self.draggedTab = tab
            self.dragTouchOffset = location.x - tabView.center.x
            self.barView.bringSubviewToFront(tabView)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            UIView.animate(withDuration: 0.18, delay: 0.0, options: [.beginFromCurrentState], animations: {
                tabView.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                tabView.alpha = 0.85
            }, completion: nil)
        case .changed:
            guard let tab = self.draggedTab, let tabView = self.tabViews[tab] else {
                return
            }
            let innerInset = chitgramTabBarPreviewInnerInset
            let minX = innerInset + self.itemWidth * 0.5
            let maxX = innerInset + self.itemWidth * (CGFloat(self.order.count) - 0.5)
            let centerX = max(minX, min(maxX, location.x - self.dragTouchOffset))
            tabView.center = CGPoint(x: centerX, y: tabView.center.y)

            // The place the tab is over; the others step aside.
            let place = max(0, min(self.order.count - 1, Int((centerX - innerInset) / max(1.0, self.itemWidth))))
            if let current = self.order.firstIndex(of: tab), current != place {
                self.order.remove(at: current)
                self.order.insert(tab, at: place)
                UISelectionFeedbackGenerator().selectionChanged()
                self.applyLayout(animated: true)
            }
        case .ended:
            guard self.draggedTab != nil else {
                return
            }
            self.endDragAppearance()
            self.applyLayout(animated: true)
            if let model = self.model, model.tabs != self.order {
                self.reorder?(self.order)
            }
        case .cancelled, .failed:
            guard self.draggedTab != nil else {
                return
            }
            self.endDragAppearance()
            if let model = self.model {
                self.order = model.tabs
            }
            self.applyLayout(animated: true)
        default:
            break
        }
    }
}
