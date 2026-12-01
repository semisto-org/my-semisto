module Mcp
  # LE CATALOGUE DE L'API, LU PAR UN AGENT.
  #
  # Le serveur MCP n'écrit AUCUNE opération à la main : il lit la spec OpenAPI
  # que l'app génère déjà (`OpenapiGenerator`, servie à `/api/v1/openapi.json`)
  # et que la porte de complétude garde à jour. Une route ajoutée à l'API est
  # donc visible ici le jour même, sans qu'on touche au MCP — c'est le même
  # dividende « écrit une fois, hérité » que la spine des recordings.
  class ApiCatalog
    METHODS = %w[get post put patch delete].freeze
    SUMMARY_MAX = 160

    Operation = Struct.new(:method, :path, :summary, :spec, keyword_init: true) do
      def key = "#{method.upcase} #{path}"
      def read? = method == "get"
      def section = path.split("/").reject(&:blank?).first.to_s
    end

    def initialize(spec = OpenapiGenerator.call)
      @spec = spec
    end

    def operations
      @operations ||= @spec.fetch("paths").flat_map do |path, item|
        item.filter_map do |method, op|
          next unless METHODS.include?(method) && op.is_a?(Hash)
          Operation.new(method: method, path: path, summary: op["summary"].to_s, spec: op)
        end
      end
    end

    # Tous les mots de `query` doivent apparaître (sans accents ni casse) dans la
    # méthode, le chemin, le résumé ou la description de l'opération.
    def search(query: nil, section: nil, only_reads: false)
      words = normalize(query).split
      operations.select do |op|
        next false if only_reads && !op.read?
        next false if section.present? && op.section != section.to_s.delete_prefix("/")
        haystack = normalize([ op.key, op.summary, op.spec["description"] ].join(" "))
        words.all? { |w| haystack.include?(w) }
      end
    end

    def sections
      operations.group_by(&:section).transform_values(&:size).sort.to_h
    end

    # Le gabarit exact (`/recordings/{id}`) ou un chemin concret
    # (`/recordings/42`) : un agent a souvent le second sous la main.
    def find(method, path)
      method = method.to_s.downcase
      path = self.class.normalize_path(path)
      operations.find { |op| op.method == method && op.path == path } ||
        operations.find { |op| op.method == method && template_regexp(op.path).match?(path) }
    end

    # L'opération avec ses `$ref` résolus : l'agent n'a pas à aller chercher les
    # schémas ailleurs pour composer sa requête.
    def describe(op)
      {
        "method" => op.method.upcase,
        "path" => op.path,
        "operation" => resolve(op.spec, depth: 0)
      }
    end

    def self.normalize_path(path)
      path = path.to_s.strip
      path = path.sub(%r{\A(https?://[^/]+)?}, "")
      path = path.delete_prefix("/api/v1")
      path = "/#{path}" unless path.start_with?("/")
      path.split("?").first.to_s.chomp("/").presence || "/"
    end

    private

    def template_regexp(template)
      pattern = template.split(/(\{[^}]+\})/).map { |part| part.start_with?("{") ? "[^/]+" : Regexp.escape(part) }.join
      /\A#{pattern}\z/
    end

    def resolve(node, depth:)
      return node if depth > 6
      case node
      when Hash
        if (ref = node["$ref"]).is_a?(String) && ref.start_with?("#/components/schemas/")
          target = @spec.dig("components", "schemas", ref.split("/").last)
          return target ? resolve(target, depth: depth + 1) : node
        end
        node.transform_values { |v| resolve(v, depth: depth) }
      when Array
        node.map { |v| resolve(v, depth: depth) }
      else
        node
      end
    end

    def normalize(text)
      I18n.transliterate(text.to_s).downcase
    end
  end
end
