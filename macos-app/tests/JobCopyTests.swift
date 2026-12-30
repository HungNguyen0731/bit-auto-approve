import Foundation

@main enum JobCopyTests {
    static func main() {
        var failures = 0
        func check(_ name: String, _ got: String, _ want: String) { print(got == want ? "ok   \(name)" : "FAIL \(name): \(got)"); if got != want { failures += 1 } }
        check("first copy", JobCopy.name(of: "Duyệt dev", existing: ["Duyệt dev"]), "Duyệt dev (bản sao)")
        check("second copy", JobCopy.name(of: "Duyệt dev", existing: ["Duyệt dev", "duyệt dev (bản sao)"]), "Duyệt dev (bản sao 2)")
        check("copy of a copy", JobCopy.name(of: "Duyệt dev (bản sao 2)", existing: ["Duyệt dev (bản sao)", "Duyệt dev (bản sao 2)"]), "Duyệt dev (bản sao 3)")
        check("other brackets stay", JobCopy.name(of: "Duyệt (qc)", existing: []), "Duyệt (qc) (bản sao)")
        exit(failures == 0 ? 0 : 1)
    }
}
