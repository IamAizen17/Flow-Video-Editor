import Foundation

final class PreviewLRUList<Key: Hashable> {
    private final class Node {
        let key: Key
        weak var previous: Node?
        var next: Node?

        init(key: Key) {
            self.key = key
        }
    }

    private var nodes: [Key: Node] = [:]
    private var head: Node?
    private var tail: Node?

    var count: Int { nodes.count }
    var leastRecentKey: Key? { head?.key }
    var mostRecentKey: Key? { tail?.key }

    func touch(_ key: Key) {
        if let existing = nodes[key] {
            detach(existing)
            append(existing)
        } else {
            let node = Node(key: key)
            nodes[key] = node
            append(node)
        }
    }

    @discardableResult
    func remove(_ key: Key) -> Bool {
        guard let node = nodes.removeValue(forKey: key) else { return false }
        detach(node)
        return true
    }

    func removeLeastRecent() -> Key? {
        guard let node = head else { return nil }
        let key = node.key
        _ = remove(key)
        return key
    }

    func removeAll() {
        nodes.removeAll(keepingCapacity: false)
        head = nil
        tail = nil
    }

    private func detach(_ node: Node) {
        if let previous = node.previous {
            previous.next = node.next
        } else {
            head = node.next
        }
        if let next = node.next {
            next.previous = node.previous
        } else {
            tail = node.previous
        }
        node.previous = nil
        node.next = nil
    }

    private func append(_ node: Node) {
        node.previous = tail
        node.next = nil
        if let tail {
            tail.next = node
        } else {
            head = node
        }
        tail = node
    }
}
