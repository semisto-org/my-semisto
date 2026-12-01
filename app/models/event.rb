class Event < ApplicationRecord
  belongs_to :bucket, class_name: "Project", optional: true
  belongs_to :target, polymorphic: true
  belongs_to :actor, class_name: "User"
  # ISC-239 — quand l'Event est produit pendant une impersonation, il reste
  # rattaché à la session d'impersonation → l'acteur réel (superadmin) est
  # récupérable, alors que `actor` reste l'utilisateur impersoné.
  belongs_to :impersonation_session, optional: true

  scope :recent, -> { order(created_at: :desc) }

  # Événements visibles par un utilisateur dans un hub — miroir exact de
  # `Recording.visible_to` (ISC-179/180) : dans le hub ET (projet all_access, OU
  # membre du projet, OU admin du hub). Enforcé en SQL, jamais par post-filtrage.
  # Les rapports « activité d'une personne » (ISC-39, art. 1161 #8) s'appuient
  # dessus : un rapport ne doit pas être une porte dérobée vers un projet fermé.
  # ISC-1133 (#1181) — MÊME EXCEPTION GOUVERNÉE que `Recording.visible_to`, et
  # pour la même raison : l'activité du Terranova Builder se lit depuis tous les
  # hubs. Si elle ne suivait pas la visibilité des recordings, le fil d'une
  # demande afficherait ses commentaires sans les événements qui les entourent —
  # une histoire à trous, qui se lit comme une fuite du contraire.
  #
  # En SQL, dans la même relation, et seulement pour le projet builder :
  # l'isolation inter-hubs de tout le reste ne bouge pas.
  scope :visible_to, ->(user, hub) {
    base = where(bucket_id: Project.where(hub_id: hub.id).select(:id))
    base = if user && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
      base
    else
      accessible_project_ids =
        Project.where(hub_id: hub.id)
               .where("projects.access = 'all_access' OR projects.id IN (?)",
                      ProjectMembership.where(user_id: user&.id).select(:project_id))
               .select(:id)
      where(bucket_id: accessible_project_ids)
    end

    next base unless user

    # Une SOUS-REQUÊTE et non un `pick` : `visible_to` est sur le chemin de
    # rendu de chaque écran d'activité, et une requête de plus par appel s'y
    # mesure (le banc ISC-884 compte les requêtes du résumé de pointage).
    base.or(where(bucket_id: Project.where(kind: "builder").select(:id)))
  }

  # ISC-239 — annotation automatique de l'acteur réel. Posée AU NIVEAU MODÈLE
  # (leçon « spine invariants need model-level enforcement ») : tout chemin de
  # création — `Recording#record_event!`, `Event.create!` direct, API polymorphe
  # — hérite l'annotation dès qu'une impersonation est active, sans dépendre du
  # contrôleur. Une valeur déjà posée explicitement n'est jamais écrasée.
  before_create :annotate_real_actor

  # L'acteur réel : le superadmin s'il y a impersonation, sinon l'`actor` visible.
  def real_actor = impersonation_session&.superadmin || actor

  # Cet Event a-t-il été produit sous une identité empruntée ?
  def impersonated? = impersonation_session_id.present?

  private

  def annotate_real_actor
    return if impersonation_session_id.present?
    active = Current.impersonation
    self.impersonation_session_id = active.id if active&.open?
  end
end
