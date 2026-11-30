/// 从 JSON 根节点出发的对象键和数组下标序列。
public struct LYJSONPath: Sendable, Hashable {
    /// 对象键按完整字符串匹配，数组下标从零开始。
    public enum Component: Sendable, Hashable {
        case key(String)
        case index(Int)
    }

    /// 按遍历顺序排列的路径段。
    public let components: [Component]

    /// 空数组表示根节点。
    public init(_ components: [Component]) {
        self.components = components
    }
}
