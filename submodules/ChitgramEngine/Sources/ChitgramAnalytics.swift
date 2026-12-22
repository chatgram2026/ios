import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChitgramCore

/// Chitgram's anonymous growth counters in the Android app's Firestore (Android `AnalyticsRemote`): installs and
/// logins. Only "+1" leaves the device: no device id, no user id.
public enum ChitgramAnalytics {
    private static let installCountedKey = "fenix_install_counted"
    private static let countedAccountsKey = "chitgram_counted_accounts"

    private static func info(_ key: String) -> String? {
        let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    private static var defaults: UserDefaults {
        return ChitgramPreferences.shared.userDefaults
    }

    private static func commit(writes: [[String: Any]], completion: @escaping (Bool) -> Void) {
        guard let projectId = self.info("ChitgramFirebaseProjectId"), let apiKey = self.info("ChitgramFirebaseApiKey"), let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(projectId)/databases/(default)/documents:commit?key=\(apiKey)") else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["writes": writes])
        URLSession.shared.dataTask(with: request, completionHandler: { _, response, error in
            let ok = error == nil && ((response as? HTTPURLResponse).map { (200 ..< 300).contains($0.statusCode) } ?? false)
            DispatchQueue.main.async {
                completion(ok)
            }
        }).resume()
    }

    private static func document(_ path: String) -> String? {
        guard let projectId = self.info("ChitgramFirebaseProjectId") else {
            return nil
        }
        return "projects/\(projectId)/databases/(default)/documents/\(path)"
    }

    /// `counter.allUsers += 1`, creating the document when it is missing.
    private static func increment(_ path: String) -> [String: Any]? {
        guard let name = self.document(path) else {
            return nil
        }
        return [
            "update": ["name": name, "fields": [String: Any]()],
            "updateMask": ["fieldPaths": [String]()],
            "updateTransforms": [["fieldPath": "allUsers", "increment": ["integerValue": "1"]]]
        ]
    }

    /// This install counted once: +1 to the installs counter, remembered by a mark on the device.
    ///
    /// Until 2026-12-22 a document named after the device's `identifierForVendor` was created with it. That is a
    /// device id leaving the phone, and the App Privacy answers list none, so only the "+1" is sent now. The mark is
    /// set before the request (every account's services call this at launch) and taken back when the request fails.
    public static func addInstallIfFirstTime() {
        if self.defaults.bool(forKey: self.installCountedKey) {
            return
        }
        guard let increment = self.increment("uniqueInstallUsersCount/usersCount") else {
            return
        }
        self.defaults.set(true, forKey: self.installCountedKey)
        self.commit(writes: [increment], completion: { ok in
            if !ok {
                self.defaults.set(false, forKey: self.installCountedKey)
            }
        })
    }

    /// An account signed in on this device for the first time: +1 to the logins counter.
    public static func addAccountIfNew(accountPeerId: EnginePeer.Id) {
        let id = String(accountPeerId.toInt64())
        if (self.defaults.stringArray(forKey: self.countedAccountsKey) ?? []).contains(id) {
            return
        }
        guard let increment = self.increment("users/usersCount") else {
            return
        }
        self.commit(writes: [increment], completion: { ok in
            if ok {
                var counted = self.defaults.stringArray(forKey: self.countedAccountsKey) ?? []
                if !counted.contains(id) {
                    counted.append(id)
                    self.defaults.set(counted, forKey: self.countedAccountsKey)
                }
            }
        })
    }
}
