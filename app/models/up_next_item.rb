# Une ligne de la liste « À suivre » d'une personne — leur « Up Next ».
#
# Ce que la personne compte faire ENSUITE, choisi à la main. Indépendant des
# échéances : c'est justement ce qui le distingue d'un tri par date.
class UpNextItem < ApplicationRecord
  belongs_to :user
  belongs_to :recording

  validates :recording_id, uniqueness: { scope: :user_id }

  scope :ordered, -> { order(:position, :id) }

  # Bascule. Renvoie true si l'élément vient d'être ajouté.
  #
  # Le geste vit sur le modèle : l'API polymorphe pourrait sinon l'écrire à la
  # main et rater la position — la liste perdrait son ordre, qui EST son sens.
  def self.toggle!(user:, recording:)
    existant = find_by(user: user, recording: recording)
    return false if existant&.destroy

    create!(user: user, recording: recording,
            position: (where(user: user).maximum(:position) || -1) + 1)
    true
  end

  # Les enregistrements « à suivre » d'une personne, dans l'ordre choisi et
  # bornés à ce qu'elle a le droit de voir : une tâche d'un projet qu'on quitte
  # ne doit pas rester dans sa liste.
  def self.recordings_for(user, hub)
    ids = where(user: user).ordered.pluck(:recording_id)
    return [] if ids.empty?

    par_id = Recording.visible_to(user, hub).active.where(id: ids)
                      .preload(:recordable, :bucket, parent: :recordable).index_by(&:id)
    # Une tâche COCHÉE quitte la liste (2026-10-08) : sans ce filtre, cocher une
    # prioritaire la terminait bien, mais elle revenait aussitôt à sa place, case
    # vide — « ça ne se coche pas ». Rouverte, elle y retrouve son rang : on ne
    # détruit pas le choix, on cesse de montrer ce qui est fait.
    ids.filter_map { |id| par_id[id] }.reject { |r| MyTasksQuery.finished?(r) }
  end
end
