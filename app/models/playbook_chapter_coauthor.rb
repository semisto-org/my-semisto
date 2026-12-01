# Un co-auteur de chapitre : accordé par un admin du hub (Michael), il peut
# ajouter, modifier et supprimer les pages du chapitre.
class PlaybookChapterCoauthor < ApplicationRecord
  belongs_to :playbook_chapter
  belongs_to :user
  belongs_to :granted_by, class_name: "User", optional: true

  validates :user_id, uniqueness: { scope: :playbook_chapter_id }
end
