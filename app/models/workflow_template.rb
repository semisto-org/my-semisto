# 2026-10-28 (Michael) — remplir le workflow d'un type d'activité : avec le
# workflow conseillé (le déroulé décrit par Michael, revu par une passe UX et
# coordination), ou en copiant celui d'une autre activité du hub.
#
# Les emails automatiques qui existent déjà (confirmation, relances d'acompte,
# rappel J-7, solde, avis) restent pour l'instant au job
# `AcademyLifecycleEmailsJob` : le workflow conseillé ne les double pas.
class WorkflowTemplate
  # Le déroulé conseillé. `offset` = jours depuis le repère (négatif = avant).
  DEFAULT = [
    { phase: "prepare", title: "Définir l'essentiel", anchor: "created", offset: 0, actions: [
      { kind: "task", title: "Choisir les animateur·rices", assignee_role: "coordination", due_offset_days: 14, auto_check: "trainers" },
      { kind: "task", title: "Réserver le ou les lieux", assignee_role: "coordination", due_offset_days: 14, auto_check: "location" },
      { kind: "task", title: "Poser les dates des séances", assignee_role: "coordination", due_offset_days: 14, auto_check: "dates" },
      { kind: "task", title: "Fixer les prix et l'acompte", assignee_role: "coordination", due_offset_days: 21, auto_check: "prices" }
    ] },
    { phase: "publish", title: "Publier sur le site", anchor: "published", offset: 0, actions: [
      { kind: "task", title: "Mettre la page de la session en ligne sur semisto.org", assignee_role: "communication", due_offset_days: 3, auto_check: "website" }
    ] },
    { phase: "before", title: "Vérifier le remplissage", anchor: "first_day", offset: -21, actions: [
      { kind: "task", title: "Décider si la session est maintenue, relancée ou annulée", assignee_role: "coordination", due_offset_days: 2 }
    ] },
    { phase: "before", title: "Infos pratiques aux participant·es", anchor: "each_block", offset: -7, actions: [
      { kind: "email", title: "Infos pratiques et covoiturage", recipients: %w[participants], send_mode: "auto", catch_up: true,
        subject: "{activite} : tout ce qu'il faut savoir pour le {date_debut}",
        body: "<p>Bonjour {prenom},</p><p>On se retrouve le {date_debut} à {heure_debut}, à {lieu} ({adresse_lieu}).</p>" \
              "<p>À prévoir : des bottes, des vêtements de pluie et un pique-nique pour midi.</p>" \
              "<p>Pour partager la route, inscris-toi au covoiturage : {lien_covoiturage}</p><p>À très vite,<br>L'équipe Semisto Academy</p>" }
    ] },
    { phase: "before", title: "Détails pour l'équipe de formation", anchor: "each_block", offset: -7, actions: [
      { kind: "email", title: "Détails pour l'équipe", recipients: %w[trainers coordination], send_mode: "review", catch_up: false,
        subject: "{session} : participant·es et logistique",
        body: "<p>Bonjour {prenom},</p><p>Voici les infos utiles pour {session}, le {date_debut} à {lieu} :</p><p>{liste_participants}</p><p>Merci !</p>" }
    ] },
    { phase: "before", title: "Préparer la logistique", anchor: "each_block", offset: -2, actions: [
      { kind: "task", title: "Préparer le matériel et les supports", assignee_role: "trainers", due_offset_days: 1 },
      { kind: "event", title: "Préparation logistique", duration_minutes: 60 }
    ] },
    { phase: "during", title: "Fin de journée de formation", anchor: "each_day", offset: 0, at_time: "18:00", actions: [
      { kind: "task", title: "Déposer les photos et documents du jour", assignee_role: "trainers", due_offset_days: 0 },
      { kind: "email", title: "Documents et photos sur My Semisto", recipients: %w[participants], send_mode: "auto", catch_up: false,
        subject: "Merci pour cette journée ! Les documents arrivent sur My Semisto",
        body: "<p>Bonjour {prenom},</p><p>Merci pour cette belle journée.</p><p>Les documents et les photos seront disponibles dans My Semisto : {lien_my_semisto}</p><p>À bientôt !</p>" }
    ] },
    { phase: "after", title: "Réceptionner les dépenses", anchor: "last_day", offset: 3, actions: [
      { kind: "email", title: "Demande des dépenses", recipients: %w[trainers], send_mode: "auto", catch_up: false,
        subject: "{session} : tes dépenses d'ici le {echeance}",
        body: "<p>Bonjour {prenom},</p><p>Peux-tu encoder tes dépenses et notes de frais pour {session} d'ici le {echeance} ?</p><p>Merci !</p>" },
      { kind: "task", title: "Relancer les dépenses manquantes", assignee_role: "coordination", due_offset_days: 11, auto_check: "expenses" }
    ] },
    { phase: "close", title: "Clôturer administrativement", anchor: "last_day", offset: 21, actions: [
      { kind: "task", title: "Facturer et vérifier que tout est payé", assignee_role: "administration", due_offset_days: 7, auto_check: "payments" }
    ] }
  ].freeze

  def self.apply_default!(type) = new(type).apply_default!
  def self.copy!(from:, to:) = new(to).copy_from!(from)

  def initialize(type)
    @type = type
  end

  # N'écrase jamais : un type qui a déjà des étapes est laissé tel quel.
  def apply_default!
    return false if @type.workflow_steps.exists?

    WorkflowStep.transaction do
      DEFAULT.each_with_index do |spec, index|
        step = @type.workflow_steps.create!(phase: spec[:phase], title: spec[:title], anchor: spec[:anchor],
                                            offset_days: spec[:offset], at_time: spec[:at_time] || "09:00",
                                            position: index)
        spec[:actions].each_with_index do |action, i|
          step.actions.create!(action.merge(position: i))
        end
      end
    end
    true
  end

  def copy_from!(source)
    return false if @type.workflow_steps.exists? || source.hub_id != @type.hub_id || source == @type

    WorkflowStep.transaction do
      source.workflow_steps.includes(actions: :rich_text_body).each do |step|
        copy = @type.workflow_steps.create!(step.slice(:phase, :title, :anchor, :offset_days, :at_time, :position))
        step.actions.each do |action|
          copy.actions.create!(action.slice(:kind, :position, :title, :assignee_role, :due_offset_days, :auto_check,
                                            :recipients, :subject, :send_mode, :catch_up, :duration_minutes)
                                     .merge(body: action.body&.body&.to_html))
        end
      end
    end
    true
  end
end
