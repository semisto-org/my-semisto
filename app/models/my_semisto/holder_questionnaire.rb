module MySemisto
  # 7b.4-V1.x T4 (ISC-519, D8) — les questionnaires du porteur : questionnaire
  # TERRAIN et WISHLIST. Ils n'ont pas de table à eux : leurs réponses vont
  # directement dans l'analyse de site du designer (section « Observations du
  # porteur »), là où elles servent. Une réponse porte QUI a répondu et QUAND —
  # sans quoi le designer ne saurait pas d'où sort la phrase qu'il lit.
  #
  # Successeur du legacy `design_client_contributions` (terrain_questionnaire,
  # wishlist, plant_journal), dont les 35 lignes de prod sont des coquilles vides.
  class HolderQuestionnaire
    SECTION = "client_observations".freeze

    # Les questions posées au porteur, dans l'ordre de la conversation. Chaque
    # clé pointe le champ de la section « Observations du porteur » de l'analyse
    # (SiteAnalysisSections) : le porteur écrit DANS le formulaire du designer.
    FIELDS = %w[expectations uses constraints wishlist].freeze

    # Trace d'attribution, rangée à part des réponses (elle n'est pas du contenu).
    META_KEY = "legacy_holder_answers_meta".freeze

    def initialize(analysis)
      @analysis = analysis
    end

    def answer(field) = @analysis ? @analysis.field(SECTION, field).to_s : ""

    def answered_count = FIELDS.count { |f| answer(f).strip.present? }

    def meta(field)
      return nil unless @analysis
      @analysis.sections.dig(META_KEY, field)
    end

    def write(field, value, by:)
      return nil unless FIELDS.include?(field.to_s)

      @analysis.write_field(SECTION, field, value.to_s)
      stamp(field, by)
      answer(field)
    end

    private

    # L'horodatage et l'auteur voyagent avec la réponse, hors des champs de
    # texte : le designer lit « — {nom}, le {date} » sous la réponse, et le
    # champ reste éditable de son côté sans emporter la signature.
    def stamp(field, member)
      meta = (@analysis.sections[META_KEY] || {}).merge(
        field.to_s => { "by" => member&.name.to_s, "at" => Time.current.iso8601 }
      )
      @analysis.update!(sections: @analysis.sections.merge(META_KEY => meta))
    end
  end
end
