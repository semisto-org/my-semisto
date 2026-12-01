# 7b.4-V1.x T1 (ISC-514) — l'entrevue du porteur de projet : ce qu'il a dit,
# structuré. Une par projet. Les réponses sont un JSONB libre (les questions de
# la trame évoluent sans migration) ; les notes gardent ce qui déborde du cadre.
class Interview < ApplicationRecord
  include Recordable

  # Les questions canoniques de l'entrevue Semisto (trame « Observation /
  # Entrevue » de la méthodologie). Ordre = ordre de la conversation.
  QUESTIONS = %w[
    motivations objectifs usages_actuels usages_reves
    temps_disponible competences budget horizon
    alimentation contraintes histoire_du_lieu attentes_esthetiques
  ].freeze

  def answer(key) = responses[key.to_s].to_s

  def write_answer(key, value)
    return nil unless QUESTIONS.include?(key.to_s)
    update!(responses: responses.merge(key.to_s => value.to_s))
    answer(key)
  end

  def answered_count = QUESTIONS.count { |q| answer(q).strip.present? }
end
