module Knowledge
  class Response
    Invalid = Class.new(StandardError)
    ENTRY = {
      title: { type: "string" }, body: { type: "string" }, reasoning: { type: "string" },
      confidence: { type: "number", minimum: 0, maximum: 1 },
      topic_names: { type: "array", items: { type: "string" } }
    }.freeze
    DECISION = {
      knowledge_source_id: { type: "integer" }, action: { type: "string", enum: %w[approve block] },
      rationale: { type: "string" }
    }.freeze

    def self.format(key)
      fields = key == "decisions" ? DECISION : ENTRY
      item = { type: "object", properties: fields, required: fields.keys.map(&:to_s), additionalProperties: false }
      schema = { type: "object", properties: { key => { type: "array", items: item } }, required: [ key ], additionalProperties: false }
      { type: "json_schema", json_schema: { name: "knowledge_#{key}", strict: true, schema: schema } }
    end

    def self.entries(response)
      entries = collection(response, "entries")
      entries.each do |entry|
        next if entry.is_a?(Hash) && %w[title body reasoning].all? { |key| entry[key].is_a?(String) && entry[key].present? } &&
          entry["confidence"].is_a?(Numeric) && entry["confidence"].between?(0, 1) &&
          entry.fetch("topic_names", []).is_a?(Array) && Array(entry["topic_names"]).all? { |name| name.is_a?(String) }

        raise Invalid, "Invalid knowledge entry"
      end
      entries.uniq { |entry| entry.fetch("body").squish }
    end

    def self.decisions(response, ids)
      decisions = collection(response, "decisions")
      unless decisions.all? { |row| row.is_a?(Hash) && row["knowledge_source_id"].is_a?(Integer) && row["action"].in?(%w[approve block]) } &&
          decisions.pluck("knowledge_source_id").sort == ids.sort
        raise Invalid, "Expected exactly one knowledge decision per proposal"
      end
      decisions
    end

    def self.collection(response, key)
      parsed = JSON.parse(response)
      # Older extractions returned a bare array. A different or mixed envelope
      # must not masquerade as a successful run with zero findings.
      return parsed if key == "entries" && parsed.is_a?(Array)
      return parsed[key] if parsed.is_a?(Hash) && parsed.keys == [ key ] && parsed[key].is_a?(Array)

      raise Invalid, "Expected knowledge #{key}"
    end
    private_class_method :collection
  end
end
