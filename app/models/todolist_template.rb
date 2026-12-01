# Un modèle de liste de tâches — leur « To-do List Template ».
#
# Il vit au HUB et non dans un projet : c'est tout son intérêt, on le dépose dans
# n'importe lequel. Chez Semisto, chaque plantation de jardin-forêt et chaque
# formation refont la même vingtaine d'étapes ; les retaper à chaque fois, c'est
# le travail que ce modèle supprime.
class TodolistTemplate < ApplicationRecord
  belongs_to :hub
  belongs_to :creator, class_name: "User"

  has_many :items, -> { order(:position, :id) },
           class_name: "TodolistTemplateItem", dependent: :destroy,
           inverse_of: :todolist_template

  validates :name, presence: true

  scope :ordered, -> { order(:name) }

  # Les tâches du modèle arrivent EN BLOC, une par ligne (« Planter | J+7 ») :
  # c'est la forme sous laquelle on a une checklist en tête. Le bloc REMPLACE
  # les tâches existantes. L'analyse d'une ligne vit sur `TodolistTemplateItem`
  # (#811) ; ce remplacement, lui, vit ici pour que l'écran des Réglages et
  # l'API (`PATCH /api/v1/hub_settings/todolist_templates/{id}`) l'écrivent de
  # la même façon.
  def replace_items_from_text!(texte)
    items.destroy_all
    texte.to_s.split("\n").filter_map { |ligne| TodolistTemplateItem.parse_line(ligne) }
         .each_with_index { |champs, i| items.create!(**champs, position: i) }
  end

  # Dépose le modèle dans un todoset : une liste, puis ses tâches DANS L'ORDRE.
  #
  # Le geste vit sur le modèle et passe par `Recording.compose!`, comme toute
  # création de la spine : une liste fabriquée à la main manquerait son
  # enregistrement, donc son fil d'activité, ses abonnements et sa corbeille.
  #
  # Ce que le modèle ne porte PAS, et pourquoi : les assignés. Une personne
  # inscrite dans un modèle et absente du projet cible recevrait une tâche
  # invisible dans « Mes tâches » — c'est exactement la règle qu'on a posée sur
  # l'API des assignations (ISC-440). Le modèle décrit le travail, pas qui le fait.
  # #811 — `anchor` est la date sur laquelle l'échéancier se cale. Chaque item qui
  # porte un décalage reçoit `ancrage + décalage` ; ceux qui n'en portent pas
  # restent sans échéance. Par défaut, aujourd'hui — le cas courant, « je lance ce
  # chantier maintenant » — mais l'écran de dépose laisse choisir, parce qu'on
  # prépare souvent une plantation datée d'un mois plus tard.
  def instantiate!(todoset:, actor:, anchor: nil)
    raise ArgumentError, "todoset requis" unless todoset&.recordable.is_a?(Todoset)

    ancrage = anchor || Date.current

    transaction do
      liste = Recording.compose!(bucket: todoset.bucket, creator: actor, parent: todoset,
                                 recordable: Todolist.new, title: name)
      liste.recordable.description = description if description.present?
      liste.recordable.save!
      liste.record_event!(actor: actor, action: "created")

      items.each do |item|
        tache = Recording.compose!(bucket: todoset.bucket, creator: actor, parent: liste,
                                   recordable: Todo.new(due_on: item.due_on_from(ancrage)), title: item.title)
        tache.recordable.update!(notes: item.notes) if item.notes.present?
      end

      liste
    end
  end
end
