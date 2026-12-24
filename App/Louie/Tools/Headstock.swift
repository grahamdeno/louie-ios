// Where the strings, posts and keys sit on the painted headstocks. The numbers are the art's own (tabs heads.js), unchanged.
import CoreGraphics

struct HeadString { let nut: CGFloat; let post: CGPoint; let radius: CGFloat; let left: Bool; let key: CGRect }
struct Headstock { let image: String; let size: CGSize; let nutY: CGFloat; let strings: [HeadString] }

extension Headstock {
    static let acoustic = Headstock(image: "head-acoustic", size: CGSize(width: 1485, height: 2080), nutY: 1856, strings: [
        HeadString(nut: 540, post: CGPoint(x: 491, y: 1417), radius: 58, left: true, key: CGRect(x: 73, y: 1386, width: 169, height: 189)),
        HeadString(nut: 620, post: CGPoint(x: 454, y: 914), radius: 57, left: true, key: CGRect(x: 61, y: 894, width: 168, height: 189)),
        HeadString(nut: 699, post: CGPoint(x: 440, y: 433), radius: 57, left: true, key: CGRect(x: 41, y: 418, width: 168, height: 188)),
        HeadString(nut: 786, post: CGPoint(x: 1044, y: 433), radius: 57, left: false, key: CGRect(x: 1278, y: 418, width: 168, height: 188)),
        HeadString(nut: 864, post: CGPoint(x: 1031, y: 914), radius: 57, left: false, key: CGRect(x: 1258, y: 895, width: 169, height: 188)),
        HeadString(nut: 944, post: CGPoint(x: 994, y: 1417), radius: 58, left: false, key: CGRect(x: 1245, y: 1387, width: 169, height: 188))
    ])
    static let electric = Headstock(image: "head-electric", size: CGSize(width: 1338, height: 2080), nutY: 1856, strings: [
        HeadString(nut: 520, post: CGPoint(x: 409, y: 1427), radius: 48, left: true, key: CGRect(x: 41, y: 1252, width: 158, height: 191)),
        HeadString(nut: 592, post: CGPoint(x: 477, y: 1022), radius: 48, left: true, key: CGRect(x: 101, y: 834, width: 158, height: 191)),
        HeadString(nut: 660, post: CGPoint(x: 540, y: 620), radius: 48, left: true, key: CGRect(x: 170, y: 504, width: 159, height: 190)),
        HeadString(nut: 732, post: CGPoint(x: 777, y: 440), radius: 48, left: false, key: CGRect(x: 974, y: 356, width: 158, height: 190)),
        HeadString(nut: 800, post: CGPoint(x: 871, y: 836), radius: 48, left: false, key: CGRect(x: 1053, y: 710, width: 158, height: 191)),
        HeadString(nut: 870, post: CGPoint(x: 961, y: 1227), radius: 48, left: false, key: CGRect(x: 1145, y: 1065, width: 152, height: 192))
    ])
}
