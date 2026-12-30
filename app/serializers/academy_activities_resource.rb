# v2 : l'accueil « Activités » de l'Academy (`GET /api/v1/my/academy/activities`),
# sérialisé depuis `Academio::AccueilActivites`. Tous les liens mènent à un écran
# React (`Academio::LiensReact`) : aucun ne renvoie à une page v1.
#
# Les libellés qui viennent de la v1 (phases du workflow, conflits, genres
# d'échéance) sortent déjà traduits : l'écran ne réinvente pas le vocabulaire.
class AcademyActivitiesResource
  include Alba::Resource

  # L'écran React de chaque onglet.
  V2 = {
    activities: "/app/academy",
    tasks: "/app/academy/tasks",
    documents: "/app/academy/documents",
    settings: "/app/academy/settings/promo-codes",
    locations: "/app/academy/directory/venues",
    ideas: "/app/academy/ideas",
    promo_codes: "/app/academy/settings/promo-codes",
    gift_vouchers: "/app/academy/gift-vouchers",
    experience: "/app/academy/experience",
    # L'Annuaire (A7) : participant·es, formateur·rices, lieux, Réseau Academy.
    contacts: "/app/academy/directory",
    participants: "/app/academy/directory",
    facilitators: "/app/academy/directory/trainers",
    venues: "/app/academy/directory/venues",
    directory: "/app/academy/directory/network",
    reporting: "/app/academy/reporting/finances",
    finances: "/app/academy/reporting/finances",
    filling: "/app/academy/reporting/occupancy",
    channels: "/app/academy/reporting/channels",
    types: "/app/academy/types"
  }.freeze

  root_key :academy_activities

  attribute(:onglets) { |_| self.class.onglets }
  attribute(:sous_onglets) { |_| self.class.sous_onglets }

  attribute :actions do |_|
    { ajouter_activite: "/app/academy/sessions/new", ajouter_type: "/app/academy/types/new" }
  end

  attribute(:a_venir) { |a| a.a_venir.map { |s| self.class.session(a, s) } }
  attribute(:passees) { |a| a.passees.map { |s| self.class.session(a, s) } }

  attribute :cette_semaine do |a|
    runs = a.cette_semaine
    { total: runs.size, echeances: runs.first(8).map { |r| self.class.echeance(r) } }
  end

  attribute(:frise) { |a| self.class.frise(a) }

  # Les échéanciers en retard de toutes les sessions visibles, avec leurs
  # relances (Weekly Academy 2026-12-16).
  attribute :echeances_en_retard do |a|
    a.echeances_en_retard.map do |pa, retard|
      activite = pa.recording.bucket
      racine = activite.training_root
      {
        id: pa.recording.id,
        nom: pa.contact&.display_name.presence || pa.contact&.email.to_s,
        session: activite.name,
        couleur: self.class.couleur(activite),
        url: racine ? "#{Academio::LiensReact.session(racine.id)}?collect=#{pa.recording.id}" : Academio::LiensReact.projet(activite.id),
        retard: retard
      }
    end
  end

  def self.onglets
    AcademioHelper::ACADEMIO_TABS.keys.map { |cle| onglet(cle, I18n.t("academio.tabs.#{cle}")) }
  end

  def self.sous_onglets(section = :activities)
    AcademioHelper::ACADEMIO_TABS.dig(section, :subs).map { |cle| onglet(cle, I18n.t("academio.subtabs.#{cle}")) }
  end

  def self.onglet(cle, libelle)
    { cle: cle.to_s, libelle: libelle, url: V2.fetch(cle) }
  end

  def self.couleur(projet) = projet.training_type&.color.presence || ApplicationHelper::POLE_HEX[projet.kind.to_s] || "#5b5781"

  # La page d'une session : sa page v2 (`/app/academy/sessions/:id`, l'outil
  # « Formation » du projet) ; sans outil Formation, la page React du projet.
  def self.lien_session(projet) = Academio::LiensReact.session_ou_projet(projet)

  def self.session(accueil, projet)
    type = projet.training_type
    {
      id: projet.id,
      nom: projet.name,
      url: lien_session(projet),
      type: type && { id: type.id, nom: type.name },
      couleur: couleur(projet),
      du: projet.academy_first_day&.iso8601,
      au: projet.academy_last_day&.iso8601,
      statut: projet.academy_status,
      annulee: projet.academy_cancelled?,
      # Distinct places, chronological. Each séance contributes its location,
      # else its meeting point, else the project's training location.
      lieu: lieux_de_session(accueil.lieux_seances[projet.id], projet.training_location&.name),
      inscrits: accueil.inscrits[projet.id].to_i,
      capacite: accueil.capacite(projet),
      workflow: workflow(accueil.workflow[projet.id])
    }
  end

  # Unique names joined with « · ». `pairs` is [[location, meeting_point], …].
  # A video URL becomes « En visio ».
  def self.lieux_de_session(pairs, fallback)
    noms = Array(pairs).filter_map { |location, meeting_point| libelle_lieu(location, meeting_point, fallback) }.uniq
    noms = [ libelle_lieu(fallback) ].compact if noms.empty?
    noms.join(" · ").presence
  end

  # First non-blank candidate. A video URL becomes « En visio ».
  def self.libelle_lieu(*candidates)
    candidates.each do |candidate|
      text = candidate.to_s.squish
      next if text.blank?

      return I18n.t("academio.saison.tooltip.online") if text.match?(%r{\Ahttps?://}i)

      return text
    end
    nil
  end

  ETATS = { to_start: "a_lancer", running: "en_cours", finished: "termine" }.freeze

  def self.workflow(ligne)
    return nil unless ligne

    prochaine = ligne.next_run
    {
      etat: ETATS.fetch(ligne.state),
      phase: ligne.phase,
      phase_libelle: ligne.phase && I18n.t("academio.workflow.phases.#{ligne.phase}"),
      prochaine: prochaine && { titre: prochaine.title, echeance: prochaine.due_at&.to_date&.iso8601 },
      a_traiter: ligne.attention
    }
  end

  def self.phases = WorkflowStep::PHASES.map { |p| { cle: p, libelle: I18n.t("academio.workflow.phases.#{p}") } }

  def self.echeance(run)
    racine = run.project.training_root
    {
      id: run.id,
      titre: run.title,
      genre: run.kind,
      genre_libelle: I18n.t("academio.workflow.kinds.#{run.kind}"),
      echeance: run.due_at&.to_date&.iso8601,
      en_retard: run.overdue?,
      # Comme la v1 (`_this_week`) : un run qui n'est plus « prévu » (à relire,
      # retenu, en échec…) porte son état, c'est lui qui demande d'agir.
      statut: run.display_status,
      statut_libelle: (I18n.t("academio.workflow.session.statuses.#{run.display_status}") unless run.planned?),
      session: run.project.name,
      url: racine ? Academio::LiensReact.workflow_de_session(racine.id) : Academio::LiensReact.projet(run.project.id)
    }
  end

  def self.frise(accueil)
    f = accueil.frise
    {
      debut: f.debut.strftime("%Y-%m"),
      fin: f.fin.iso8601,
      precedent: (f.debut << 3).strftime("%Y-%m"),
      suivant: (f.debut >> 3).strftime("%Y-%m"),
      mois: f.mois.map(&:iso8601),
      phases: phases,
      lignes: f.lignes.map { |l| ligne_frise(accueil, l) },
      conges: f.conges.map { |du, au, libelle| { du: du.iso8601, au: au.iso8601, libelle: libelle } }
    }
  end

  def self.ligne_frise(accueil, ligne)
    prop = ligne.proprietaire
    type = prop.is_a?(TrainingType)
    {
      nom: prop.name,
      url: type ? AcademyTypesResource.page(prop.id) : lien_session(prop),
      couleur: type ? prop.color.presence : nil,
      seances: ligne.seances.map { |rec, conflits| seance(accueil, rec, conflits, type ? prop.color.presence : nil) }
    }
  end

  def self.seance(accueil, rec, conflits, couleur_ligne)
    entree = rec.recordable
    projet = rec.bucket
    gens = (entree.facilitator_ids.presence || projet.facilitator_ids).filter_map { |id| accueil.animateurs[id] }
    {
      id: rec.id,
      session_id: projet.id,
      session: projet.name,
      type: projet.training_type&.name,
      url: lien_session(projet),
      couleur: couleur_ligne || couleur(projet),
      du: entree.starts_at.to_date.iso8601,
      au: (entree.ends_at || entree.starts_at).to_date.iso8601,
      debut: entree.starts_at.iso8601,
      fin: entree.ends_at&.iso8601,
      journee: entree.all_day ? true : false,
      session_du: projet.starts_on&.iso8601,
      session_au: (projet.ends_on || projet.starts_on)&.iso8601,
      lieu: libelle_lieu(entree.location, entree.meeting_point, projet.training_location&.name),
      animateurs: gens,
      inscrits: accueil.inscrits_frise[projet.id].to_i,
      capacite: accueil.capacite(projet, accueil.quotas_frise[projet.id]),
      workflow: workflow(accueil.workflow_frise[projet.id]),
      conflits: Array(conflits).map { |c| I18n.t("academio.saison.conflict.#{c.kind}", detail: c.detail) }
    }
  end
end
