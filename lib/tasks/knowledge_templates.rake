require_relative "../prompt_template_data"

namespace :knowledge do
  desc "Refresh only the knowledge prompts from the standard prompt definitions"
  task populate_templates: :environment do
    %w[extract_knowledge triage_knowledge extract_knowledge_patterns].each do |key|
      data = PromptTemplateData::PROMPTS.fetch(key)
      template = PromptTemplate.find_by!(key: key)
      template.editor_note = "Populated from PromptTemplateData"
      template.update!(system_role: data.fetch(:system_role), instructions: data.fetch(:instructions),
        placeholders: PromptTemplateData::METADATA.find { |meta| meta[:key] == key }.fetch(:placeholders))
      puts "Populated #{key}"
    end
  end
end
