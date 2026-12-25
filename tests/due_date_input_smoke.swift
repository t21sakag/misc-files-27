import Foundation

@main struct DueDateInputSmoke {
    static func main() {
        for value in ["0", "3", "3-7", "3!", "3-7!", "99999", " 5 "] { precondition(DueDateInput.normalized(value) != nil, value) }
        for value in ["", " ", "-1", "a", "3-", "3--7", "!", "3!!", "1.5", "100000", "3-100000", "３", "3 7", "7-3", "7-3!"] { precondition(DueDateInput.normalized(value) == nil, value) }
        precondition(DueDateInput.normalized(" 3-7! ") == "3-7!")
        print("PASS: due date days, ranges, interval marker and rejected input")
    }
}
