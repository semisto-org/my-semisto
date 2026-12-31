# Sérialisation API d'un projet (le bucket : la colonne vertébrale). `tools` liste
# l'outillage installé avec l'id de son recording racine — de quoi enchaîner un
# `POST /recordings` (parent_id) sans second appel.
class ProjectResource
  include Alba::Resource

  root_key :project, :projects

  # #1138 — `time_tracking_enabled` se LIT ici pour tout projet, tout kind : sans lui,
  # une cliente de l'API ne peut pas dire « ce projet n'a pas le suivi du temps,
  # demande à un admin » ; elle voyait seulement ses pointages refusés.
  attributes :id, :name, :kind, :status, :access, :color, :is_template,
             :folder_id, :pole_id, :creator_id, :time_tracking_enabled, :featured,
             :nova_watch, :created_at, :updated_at

  attribute :description do |project|
    project.description.to_plain_text
  end

  # ── #1170 (ISC-1076) — « je peux le LIRE, puis-je l'ÉCRIRE ? » ───────────────
  #
  # Depuis le 2026-09-09, `GET /projects/{id}` rend 200 sur un projet du hub dont
  # on n'est pas membre : il n'y a pas de projet secret dans Terranova. Un client
  # doit donc pouvoir distinguer les deux, sans le déduire d'un 403 qu'il aurait
  # provoqué. `access` (déjà là) dit ce que le PROJET est ; `writable` dit ce que
  # le porteur du jeton peut y faire — les deux ne se déduisent pas l'un de
  # l'autre, un `invite_only` est écrivable par ses membres et par un admin du
  # hub.
  #
  # Lu sur `Current.user` : c'est le porteur du jeton, posé par
  # `Api::V1::BaseController#authenticate_api_token!`. Hors requête API (aucun
  # `Current.user`), l'attribut vaut `false` plutôt que de mentir.
  attribute :writable do |project|
    Current.user.present? && project.writable_by?(Current.user)
  end

  # LA FICHE DESIGN COMPLÈTE — ce que l'écran « Demandes » a sous les yeux.
  #
  # Les trois axes étaient POSABLES à la création sans être LISIBLES : un client
  # pouvait créer un projet en Implantation puis ne jamais vérifier qu'il l'était.
  # #1159 y ajoute tout ce que le triage lit : depuis quand la demande attend,
  # quelle est la prochaine étape, si le chantier dort, s'il a été classé sans
  # suite — et par qui il est porté. Sans ces champs, un agent qui reconstitue la
  # page devait deviner. Absent des autres kinds, où rien de tout cela n'a de sens.
  #
  # `received_on` rend `design_received_date` et non la colonne : la saisie prime,
  # `created_at` dépanne — c'est déjà la lecture de l'écran, et elle n'est jamais nulle.
  attribute :design, if: proc { |project| project.design? } do |project|
    {
      phase: project.design_phase, project_type: project.design_project_type, kind: project.design_kind,
      received_on: project.design_received_date,
      next_step: project.design_next_step.presence,
      area_m2: project.design_area_m2,
      quote_cents: project.design_quote_cents,
      planted_on: project.design_planted_on,
      on_hold_since: project.design_on_hold_since,
      on_hold_reason: project.design_on_hold_reason,
      outcome: project.design_outcome,
      outcome_note: project.design_outcome_note,
      closed_on: project.design_closed_on,
      holders: ProjectResource.holders(project),
      latest_quote: ProjectResource.latest_quote(project)
    }
  end

  def self.holders(project)
    project.project_holders.primary_first.map do |holder|
      { id: holder.id, contact_id: holder.contact_id, name: holder.contact&.civil_name, # #1176 (ISC-1104) — contrat API : casse civile
        primary: holder.primary, position: holder.position }
    end
  end

  # LE DERNIER DEVIS, à la règle de `Conceptio::RequestsController#index` : la
  # version la PLUS HAUTE, parmi les devis vivants du projet. C'est lui qui dit
  # où en est l'offre — la pastille de la page « Demandes » n'en lit pas d'autre.
  def self.latest_quote(project)
    quote = project.recordings.active.where(recordable_type: "Quote")
                   .preload(:recordable).map(&:recordable).compact.max_by(&:version)
    return nil unless quote

    { id: quote.recording&.id, version: quote.version, status: quote.status,
      sent_on: quote.sent_on, accepted_on: quote.accepted_on }
  end

  attribute :tools do |project|
    # TOUS les outils installés, chacun avec son drapeau `enabled` (bascule
    # « Customize tools ») : l'API dit l'état, elle ne cache rien — un outil
    # éteint reste adressable (POST /recordings sur sa racine, lien direct).
    project.tools.ordered.map do |tool|
      { id: tool.id, kind: tool.kind, name: tool.name, enabled: tool.enabled,
        root_recording_id: tool.root_recording_id, settings: tool.settings }
    end
  end
end
