class Answer < ApplicationRecord
  include Recordable
  has_rich_text :body

  # Répondre à une question de check-in : la réponse est un ENFANT de la
  # question, et la trace dit « answered » — pas « created » : c'est elle que
  # lisent l'activité et le rapport des check-ins. Vivait dans
  # `AnswersController` ; parité interface ↔ API (2026-10-05).
  def self.post!(question, creator:, body:)
    answer = Recording.compose!(bucket: question.bucket, creator: creator, parent: question, recordable: new)
    answer.recordable.update!(body: body)
    answer.record_event!(actor: creator, action: "answered")
    answer
  end
end
