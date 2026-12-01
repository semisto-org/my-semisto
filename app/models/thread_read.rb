# Où chacun en est dans un fil de discussion (#1444) : la date de la dernière
# lecture de la racine `root` (une ligne de salon ou un message direct). Les
# réponses d'autrui postérieures sont ses non-lus du fil.
class ThreadRead < ApplicationRecord
  belongs_to :user
  belongs_to :root, polymorphic: true

  def self.marquer!(user:, root:, at: Time.current)
    lecture = find_or_initialize_by(user: user, root_type: root.class.name, root_id: root.id)
    lecture.update!(read_at: at) if lecture.new_record? || lecture.read_at < at
    lecture
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
