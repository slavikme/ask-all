/// Written next to the settings file, so editors can offer completion and explanations.
enum SettingsSchema {
    static let text = #"""
    {
      "$schema": "http://json-schema.org/draft-07/schema#",
      "title": "AskAll settings",
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "$schema": { "type": "string" },
        "version": { "const": 1 },
        "shortcut": {
          "type": "string",
          "description": "Global shortcut, such as option+shift+space. Empty for none. Needs control, option or command, unless it is a function key."
        },
        "newChatAfterMinutes": {
          "type": "integer", "minimum": 0, "maximum": 1440,
          "description": "Opening the prompt after this many quiet minutes starts a new chat. 0 always starts a new one."
        },
        "cardWidth": { "type": "integer", "minimum": 320, "maximum": 800 },
        "history": {
          "type": "object", "additionalProperties": false, "required": ["enabled", "maxConversations"],
          "properties": {
            "enabled": { "type": "boolean", "description": "Save conversations in the history folder next to this file." },
            "maxConversations": { "type": "integer", "minimum": 1, "maximum": 1000 }
          }
        },
        "providers": { "type": "array", "description": "Cards appear in this order.", "items": { "$ref": "#/definitions/provider" } }
      },
      "definitions": {
        "provider": {
          "type": "object", "additionalProperties": false, "required": ["id", "name", "kind", "enabled"],
          "properties": {
            "id": { "type": "string", "pattern": "^[a-z0-9][a-z0-9-]{0,31}$", "description": "The name to use after @." },
            "name": { "type": "string", "minLength": 1, "maxLength": 40 },
            "kind": {
              "enum": ["claude", "grok", "codex", "ollama", "command", "page"],
              "description": "claude, grok, codex: the official command-line tool. ollama: a local Ollama server. command: your own command. page: a website shown in the card for you to use."
            },
            "enabled": { "type": "boolean" },
            "color": { "type": "string", "pattern": "^#[0-9A-Fa-f]{6}$" },
            "model": { "type": "string", "description": "claude, grok, codex, ollama. Leave out for the tool's default, or Ollama's first installed model." },
            "executable": { "type": "string", "description": "command: what to run (a name, a full path, or ~/path). claude, grok, codex: replaces the tool that was found. Needs your approval in the app." },
            "arguments": { "type": "array", "items": { "type": "string" }, "description": "command only. {prompt} is replaced with your message. Without it, the message goes to standard input." },
            "followUpArguments": { "type": "array", "items": { "type": "string" }, "description": "command only. Used from the second message on. {session} is replaced with a UUID that stays the same. Without this, earlier messages are sent along with each new one." },
            "extraArguments": { "type": "array", "items": { "type": "string" }, "description": "claude, grok, codex only. Needs your approval in the app." },
            "environment": { "type": "object", "additionalProperties": { "type": "string" }, "description": "Extra variables. Needs your approval in the app." },
            "url": { "type": "string", "description": "page: an https address, where {prompt} is replaced. ollama: the server address." },
            "continueURL": { "type": "string", "description": "command only. An https link for Continue in app. {prompt} is replaced." },
            "timeoutSeconds": { "type": "integer", "minimum": 5, "maximum": 3600, "description": "Stop after this long without any output. The default is 180." }
          }
        }
      }
    }

    """#
}
