import Foundation

struct Profile {
    var username: String = ""
    var email: String = ""
    var mobile: String = ""
    var nickname: String = ""
    var bio: String = ""
    var registerTime: String = ""
    var balance: Double = 0
    var token: String = ""
    var emailNoticeOn: Bool = false
    var wxNoticeOn: Bool = false
}

struct Dashboard {
    var userId: String = ""
    var money: Double = 0
    var deviceCount: Int = 0   // userscore 剩余设备数
    var points: Int = 0        // jf 积分
    var announcement: String = ""
    var prices: [PriceRow] = []
}

struct PriceRow: Identifiable {
    var id: String { name }
    var name: String
    var ipad: String
    var reserve: String
    var instant: String
}

struct DeviceItem: Identifiable {
    var id: String          // kid
    var rowId: String       // id
    var udid: String
    var pname: String
    var shtype: Int
    var type: String
    var chi: Int            // 0 公共池 1 独立池
    var zt: String          // normal / 掉签
    var beizhu: String
    var tjtime: Int
    var dqtime: Int

    static let shtypeNames = ["躺平版", "标准版（售后40天）", "加强版（售后180天）", "稳定版（售后330天）",
                              "摆烂版（无售后）", "高躺平版（售后20天）", "高摆烂版（售后5天）", "高标准版（售后90天）"]
    var shtypeName: String {
        (0..<DeviceItem.shtypeNames.count).contains(shtype) ? DeviceItem.shtypeNames[shtype] : "类型\(shtype)"
    }
    var isNormal: Bool { zt == "normal" || zt == "正常" }

    init(_ v: JSONValue) {
        id = v["kid"].stringValue.isEmpty ? v["id"].stringValue : v["kid"].stringValue
        rowId = v["id"].stringValue
        udid = v["udid"].stringValue
        pname = v["pname"].stringValue
        shtype = v["shtype"].intValue
        type = v["type"].stringValue
        chi = v["chi"].intValue
        zt = v["zt"].stringValue
        beizhu = v["beizhu"].stringValue
        tjtime = v["tjtime"].intValue
        dqtime = v["dqtime"].intValue
    }
}

struct SignApp: Identifiable {
    var id: String
    var name: String
    var bid: String
    var icon: String
    var desc: String
    var size: String
    var version: String
}

struct SignRecord: Identifiable {
    var id: String
    var text: String
}

struct PaymentRow: Identifiable {
    var id = UUID().uuidString
    var money: Double
    var fee: Double
    var after: Double
    var memo: String
    var createtime: String
    init(_ v: JSONValue) {
        money = v["money"].doubleValue
        fee = v["fee"].doubleValue
        after = v["after"].doubleValue
        memo = v["memo"].stringValue
        createtime = v["createtime"].stringValue
    }
}

struct KamiRow: Identifiable {
    var id: String
    var kami: String
    var shtype: Int
    var type: Int        // 0 秒出 1 预约
    var pool: Int        // 0 公共 1 独立 2 自动
    var deviceType: Int  // 0 iPhone 1 iPad
    var udid: String
    var jhtime: String
    var beizhu: String
    init(_ v: JSONValue) {
        id = v["id"].stringValue
        kami = v["kami"].stringValue
        shtype = v["shtype"].intValue
        type = v["type"].intValue
        pool = v["pool"].intValue
        deviceType = v["deviceType"].intValue
        udid = v["udid"].stringValue
        jhtime = v["jhtime"].stringValue
        beizhu = v["beizhu"].stringValue
    }
    var activated: Bool { !udid.isEmpty }
}

struct PoolAccount: Identifiable {
    var id: String
    var title: String
    var detail: String
}

struct AgentSite: Identifiable {
    var id: String
    var prefix: String
    var name: String
}

struct TicketRow: Identifiable {
    var id: String
    var title: String
    var detail: String
}
