# v2 : l'onglet « Réglages » d'une session (`GET /api/v1/my/academy/sessions/:id/reglages`),
# lu comme l'écran v1 `trainings#edit` : la session (nom, dates), le type et le
# lieu, les détails (statut, inscription, places, drapeaux, animateur·rices,
# accès My Semisto, checklist, note, album, bilan), un résumé du prix (qui se
# règle encore en v1) et « Supprimer la session ». Les listes de choix sortent
# avec leurs libellés v1 ; les personnes proposées sont celles de la v1.
class AcademySessionReglagesResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_session_reglages

  attribute(:id) { |r| r[:page_session].list.id }
  attribute(:projet_id) { |r| r[:activity].id }
  attribute(:entete) do |r|
    ps = r[:page_session]
    { session: AcademySessionResource.session(ps), onglets: AcademySessionResource.onglets(ps, false),
      reglages: "/app/academy/sessions/#{ps.list.id}/reglages" }
  end

  attribute :champs do |r|
    a = r[:activity]
    {
      nom: a.name, du: a.starts_on&.iso8601, au: a.ends_on&.iso8601,
      training_type_id: a.training_type_id, training_location_id: a.training_location_id,
      academy_status: a.academy_status, registration_mode: a.registration_mode,
      max_participants: a.max_participants.to_i,
      requires_accommodation: a.requires_accommodation ? true : false,
      share_participant_directory: a.share_participant_directory ? true : false,
      documents_sent: a.documents_sent ? true : false,
      expenses_received: a.expenses_received ? true : false,
      facilitator_ids: a.facilitator_ids_du_hub, access_contact_ids: a.access_contact_ids_du_hub, # durcissement : sans les contacts disparus
      checklist: a.checklist_text, coordinator_note: a.coordinator_note.to_s,
      photo_album_url: a.photo_album_url.to_s, activity_feedback: a.activity_feedback.to_s
    }
  end

  attribute(:types) { |r| r[:hub].training_types.order(:name).map { |t| { id: t.id, nom: t.name } } }
  attribute(:lieux) { |r| r[:hub].training_locations.order(:name).map { |l| { id: l.id, nom: l.name } } }
  attribute :statuts do |_|
    Project::ACADEMY_STATUSES.map { |s| { cle: s, libelle: I18n.t("academio.status.#{s}", default: s.humanize) } }
  end
  attribute :modes do |_|
    Project::REGISTRATION_MODES.map { |m| { cle: m, libelle: I18n.t("academio.registration_mode.#{m}", default: m.humanize) } }
  end
  attribute :animateurs_proposables do |r|
    Contact.animateurs_proposables(r[:hub], r[:activity].facilitator_ids).map { |c| { id: c.id, nom: c.display_name } }
  end
  # Comme la v1 : les contacts personnes du hub, plus ceux déjà choisis.
  attribute :acces_proposables do |r|
    ids = r[:activity].access_contact_ids.presence || [ 0 ]
    r[:hub].contacts.where("kind = 'person' OR id = ANY(ARRAY[?]::bigint[])", ids)
           .order(:first_name, :last_name, :organisation_name).map { |c| { id: c.id, nom: c.display_name } }
  end

  attribute(:gabarit) { |r| r[:activity].training_type ? true : false }
  attribute :checklist_progression do |r|
    faits, total = r[:activity].checklist_progress
    { faits: faits, total: total }
  end

  attribute :prix do |r|
    ps = r[:page_session]
    base = ps.categories.first&.recordable
    tva = r[:activity].vat_rate.to_d
    {
      base_cents: base&.price_cents,
      acompte_cents: base&.deposit_cents.to_i.positive? ? base.deposit_cents : nil,
      tva: tva.positive? ? tva.to_f : nil,
      autres_tarifs: [ ps.categories.size - 1, 0 ].max,
      packs: ps.packs,
      modifier: CHEMINS.edit_project_training_path(r[:activity], anchor: "activity-price")
    }
  end

  attribute(:seances_url) { |r| CHEMINS.participant_list_overview_path(r[:page_session].list) }

  attribute :suppression do |r|
    inscrits = r[:activity].academy_participants_count
    { admin: r[:admin], inscrits: inscrits, possible: r[:admin] && inscrits.zero?, jours: TrashPurgeJob::RETENTION.in_days.to_i }
  end
end
