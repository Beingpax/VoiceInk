import Foundation

/// Tool registration depends on both CLI features and model metadata. Recheck the
/// effective request with a synthetic provider before accepting a new CLI version.
enum CodexToolPolicy {
    static let version = "0.177.4"

    static func arguments(catalog: URL) throws -> [String] {
        let disabled = ["apps", "hooks", "plugin_hooks", "plugins", "shell_tool", "unified_exec",
                        "multi_agent", "multi_agent_v2", "image_generation", "browser_use", "computer_use",
                        "view_image", "memories", "js_repl", "code_mode", "shell_snapshot", "token_budget",
                        "deferred_executor", "request_permissions_tool", "send_message_to_user_async",
                        "current_time_reminder", "sleep_tool", "tool_suggest", "standalone_web_search",
                        "tool_search", "goals"]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let path = String(decoding: try encoder.encode(catalog.path), as: UTF8.self)
        return ["--enable", "skip_host_skill_discovery", "-c", "model_catalog_json=\(path)",
                "-c", "tools.update_plan.enabled=false", "-c", "tools.experimental_request_user_input.enabled=false",
                "-c", "web_search=\"disabled\"", "-c", "project_doc_max_bytes=0",
                "-c", "history.persistence=\"none\""] + disabled.flatMap { ["--disable", $0] }
    }

    static func restrict(_ data: Data) throws -> Data {
        guard var models = (try JSONSerialization.jsonObject(with: data) as? CodexMessage)?["models"] as? [CodexMessage],
              !models.isEmpty else { throw CodexError.incompatible }
        for index in models.indices {
            guard let slug = models[index]["slug"] as? String else { throw CodexError.incompatible }
            // Verify that model/list actually reflects this startup-only catalog.
            models[index]["display_name"] = "VoiceInk " + slug
            models[index]["shell_type"] = "disabled"
            models[index]["apply_patch_tool_type"] = NSNull()
            models[index]["experimental_supported_tools"] = []
            models[index]["multi_agent_version"] = "disabled"
            models[index]["tool_mode"] = NSNull()
            models[index]["supports_search_tool"] = false
            models[index]["node_repl_disabled"] = true
            models[index]["default_service_tier"] = NSNull()
        }
        return try JSONSerialization.data(withJSONObject: ["models": models])
    }
}
