# 7b.4-V1.x T1 (ISC-512) — l'analyse de site d'un projet design : ce qu'on a
# observé AVANT de dessiner (la demande d'Eric — « l'analyse et la réflexion
# avant la palette »). Une par projet, 12 sections structurées dans un JSONB,
# trame dans `SiteAnalysisSections`.
#
# L'écriture est PARTIELLE par construction : enregistrer un champ de « Sol »
# ne doit jamais écraser « Climat ». `write_field` fusionne, il ne remplace pas.
class SiteAnalysis < ApplicationRecord
  include Recordable

  # Écrit un champ sans toucher au reste. Retourne la valeur normalisée.
  def write_field(section_key, field_key, value)
    return nil unless SiteAnalysisSections.valid_section?(section_key)
    return nil unless SiteAnalysisSections.fields_for(section_key).include?(field_key.to_s)

    merged = sections.deep_dup
    merged[section_key.to_s] ||= {}
    merged[section_key.to_s][field_key.to_s] = normalize(value)
    update!(sections: merged)
    merged.dig(section_key.to_s, field_key.to_s)
  end

  def section(key) = sections[key.to_s] || {}

  def field(section_key, field_key) = section(section_key)[field_key.to_s]

  def zoning_categories = Array(field("zoning", "categories"))

  # T2 (ISC-517) — deux collections du porteur reprises du legacy (photos
  # client, carte d'usages) : ni sections ni texte, conservées à l'écart pour
  # que D8 les retrouve. Elles ne comptent pas dans l'avancement.
  LEGACY_COLLECTIONS = %w[legacy_client_photos legacy_client_usage_map].freeze

  def legacy_client_collections
    LEGACY_COLLECTIONS.filter_map do |key|
      values = Array(sections[key])
      [ key, values ] if values.any?
    end.to_h
  end

  # Avancement global — le chiffre que le designer regarde pour savoir s'il a
  # fini de regarder le terrain.
  def filled_fields
    SiteAnalysisSections.keys.sum { |k| SiteAnalysisSections.filled_count(k, section(k)) }
  end

  def completion_percent
    total = SiteAnalysisSections.total_fields
    return 0 if total.zero?
    ((filled_fields.to_f / total) * 100).round
  end

  private

  def normalize(value)
    case value
    when Array then value.map(&:to_s).reject(&:blank?)
    when nil then ""
    else value.to_s
    end
  end
end
