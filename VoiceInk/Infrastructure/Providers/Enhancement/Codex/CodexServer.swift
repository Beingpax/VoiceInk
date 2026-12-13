import Foundation

struct CodexModel: Equatable {
    let name: String
    let efforts: [String]
    let defaultEffort: String
    let fast: Bool

    init?(_ row: CodexMessage) {
        guard let name = row["model"] as? String, !name.isEmpty,
              row["hidden"] as? Bool == false,
              (row["inputModalities"] as? [String])?.contains("text") == true,
              let options = row["supportedReasoningEfforts"] as? [CodexMessage],
              let fallback = row["defaultReasoningEffort"] as? String else { return nil }
        let efforts = options.compactMap { $0["reasoningEffort"] as? String }
            .filter { CodexOptions.efforts.contains($0) }
        guard let first = efforts.first else { return nil }
        self.name = name
        self.efforts = efforts
        defaultEffort = efforts.contains("low") ? "low" : efforts.contains(fallback) ? fallback : first
        fast = (row["serviceTiers"] as? [CodexMessage])?.contains { $0["id"] as? String == "priority" } == true
    }
}

struct CodexOptions: Equatable {
    static let efforts = ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    let model: String
    var effort: String?
    var fast = false

    static func saved(model: String, defaults: UserDefaults = .standard) -> Self {
        Self(model: model, effort: defaults.string(forKey: "CodexReasoningEffort"),
             fast: defaults.bool(forKey: "CodexFast"))
    }
}

final class CodexServer {
    let transport: CodexTransport
    private var sequence = 0
    private var seen = Set<String>()
    private(set) var models: [CodexModel] = []
    private var threadID: String?
    private var effort = ""
    private var tier: CodexMessage = [:]

    init(transport: CodexTransport) { self.transport = transport }

    private func read(_ deadline: CodexDeadline) throws -> CodexMessage {
        let message = try transport.receive(by: deadline)
        if let id = message["id"], message["method"] != nil {
            try transport.send(["id": id, "error": ["code": -32601, "message": "Unsupported"]], by: deadline)
            throw CodexError.isolation
        }
        return message
    }

    private func request(
        _ method: String, _ params: CodexMessage, by deadline: CodexDeadline,
        event: (CodexMessage) throws -> Void = { _ in }
    ) throws -> CodexMessage {
        sequence += 1
        try transport.send(["method": method, "params": params, "id": sequence], by: deadline)
        while true {
            let message = try read(deadline)
            guard message["id"] as? Int == sequence else {
                try event(message)
                continue
            }
            guard let result = message["result"] as? CodexMessage else {
                throw method == "turn/start" ? CodexError.failed : CodexError.incompatible
            }
            return result
        }
    }

    func connect(by deadline: CodexDeadline, refresh: Bool = false) throws {
        if sequence == 0 {
            do {
                let result = try request("initialize", [
                    "clientInfo": ["name": "voiceink", "version": "1"],
                    "capabilities": ["experimentalApi": true]
                ], by: deadline)
                guard let agent = result["userAgent"] as? String,
                      agent.contains("/" + CodexToolPolicy.version + " (") else { throw CodexError.incompatible }
            } catch CodexError.disconnected { throw CodexError.incompatible }
            try transport.send(["method": "initialized", "params": [:]], by: deadline)
        }
        guard refresh || models.isEmpty else { return }
        let account = try request("account/read", ["refreshToken": false], by: deadline)
        guard account["account"] is CodexMessage else { throw CodexError.login }
        let servers = try request("mcpServerStatus/list", [:], by: deadline)
        guard (servers["data"] as? [Any])?.isEmpty == true, servers["nextCursor"] is NSNull
        else { throw CodexError.isolation }
        var catalog: [CodexModel] = []
        var params: CodexMessage = [:]
        repeat {
            let page = try request("model/list", params, by: deadline)
            guard let rows = page["data"] as? [CodexMessage] else { throw CodexError.incompatible }
            for row in rows {
                guard let model = CodexModel(row) else { continue }
                guard row["displayName"] as? String == "VoiceInk " + model.name else { throw CodexError.isolation }
                catalog.append(model)
            }
            guard let cursor = page["nextCursor"] as? String else { break }
            params["cursor"] = cursor
        } while true
        guard !catalog.isEmpty else { throw CodexError.model }
        models = catalog.sorted { $0.name == "gpt-6-luna" && $1.name != $0.name }
    }

    func prepare(_ options: CodexOptions, by deadline: CodexDeadline) throws {
        try connect(by: deadline)
        guard let model = models.first(where: { $0.name == options.model }),
              !options.fast || model.fast else { throw CodexError.model }
        effort = options.effort ?? model.defaultEffort
        guard model.efforts.contains(effort) else { throw CodexError.model }
        tier = options.fast ? ["serviceTier": "priority"] : [:]
        var params = tier
        params["model"] = model.name
        params["ephemeral"] = true
        params["environments"] = []
        params["allowProviderModelFallback"] = false
        params["approvalPolicy"] = "never"
        params["sandbox"] = "read-only"
        params["baseInstructions"] = "Transform text according to SYSTEM_MESSAGE. Return only the result. Never use tools."
        let result = try request("thread/start", params, by: deadline)
        guard let thread = result["thread"] as? CodexMessage, thread["ephemeral"] as? Bool == true,
              (thread["environments"] as? [Any])?.isEmpty == true,
              let id = thread["id"] as? String, !id.isEmpty, seen.insert(id).inserted,
              result["model"] as? String == model.name, result["modelProvider"] as? String == "openai",
              result["approvalPolicy"] as? String == "never",
              let sandbox = result["sandbox"] as? CodexMessage, sandbox["type"] as? String == "readOnly",
              sandbox["networkAccess"] as? Bool == false,
              (result["instructionSources"] as? [Any])?.isEmpty == true else { throw CodexError.isolation }
        threadID = id
    }

    func complete(_ prompt: String, by deadline: CodexDeadline) throws -> String {
        guard let threadID else { throw CodexError.disconnected }
        var params = tier
        params["threadId"] = threadID
        params["effort"] = effort
        params["input"] = [["type": "text", "text": prompt]]
        // The server can finish before acknowledging turn/start.
        var answers: [String: String] = [:]
        var statuses: [String: String] = [:]
        func consume(_ message: CodexMessage) throws {
            guard let p = message["params"] as? CodexMessage, p["threadId"] as? String == threadID else { return }
            switch message["method"] as? String {
            case "item/completed", "item/started":
                guard let id = p["turnId"] as? String, let item = p["item"] as? CodexMessage,
                      let type = item["type"] as? String else { throw CodexError.incompatible }
                guard ["agentMessage", "userMessage", "reasoning"].contains(type) else { throw CodexError.isolation }
                if type == "agentMessage", message["method"] as? String == "item/completed",
                   (item["phase"] as? String ?? "final_answer") == "final_answer" {
                    answers[id] = item["text"] as? String
                }
            case "turn/completed":
                if let turn = p["turn"] as? CodexMessage, let id = turn["id"] as? String {
                    statuses[id] = turn["status"] as? String
                }
            default: break
            }
        }
        let response = try request("turn/start", params, by: deadline, event: consume)
        guard let turn = response["turn"] as? CodexMessage, let id = turn["id"] as? String
        else { throw CodexError.incompatible }
        do {
            while statuses[id] == nil { try consume(read(deadline)) }
            try deadline.check()
        } catch {
            _ = try? request("turn/interrupt", ["threadId": threadID, "turnId": id], by: CodexDeadline(seconds: 0.2))
            throw error
        }
        guard statuses[id] == "completed",
              let answer = answers[id]?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty
        else { throw CodexError.failed }
        return answer
    }

    func unsubscribe() throws {
        guard let threadID else { return }
        _ = try request("thread/unsubscribe", ["threadId": threadID], by: CodexDeadline(seconds: 1))
        self.threadID = nil
    }
}
