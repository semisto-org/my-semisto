# G1 Phase 14 (ISC-1084, #1172) — LE MIROIR SE TIENT, hors du cycle requête.
#
# Toute modification qui compte part d'ici : titre, date/heure, lieu, notes,
# lien de visio, ajout ou retrait d'un participant ou d'un organisateur,
# annulation, corbeille, suppression. Un job et pas un appel synchrone, pour
# deux raisons — un aller-retour Google au milieu d'un `PATCH` d'événement
# ferait attendre la personne qui vient de corriger une heure, et un refus de
# Google ne doit pas annuler la modification Terranova : la source de vérité est
# ici, le miroir rattrape.
#
# Trois régimes d'échec, trois réponses :
#   • `discard_on NotConfigured` / `Disabled` — rien ne manque à réparer côté
#     job : c'est un état, pas une panne. Le rejouer cent fois ne le changerait
#     pas ; c'est le geste « Renvoyer vers Google Agenda » qui reprendra la main
#     une fois la bascule allumée ou le jeton refait ;
#   • `retry_on ApiError` — un quota, un 500, un réseau : ça repasse tout seul ;
#   • toute autre exception remonte, et Solid Queue la garde en échec visible.
class GoogleCalendarSyncJob < ApplicationJob
  queue_as :default

  discard_on GoogleCalendar::NotConfigured
  discard_on GoogleCalendar::Disabled
  discard_on ActiveJob::DeserializationError
  retry_on GoogleCalendar::ApiError, wait: :polynomially_longer, attempts: 5

  # ONE push at a time per event (2026-11-11). Creating an event enqueues
  # several pushes at once; run in parallel, each created its own Google event
  # and every guest got several invitations. The others wait their turn, then
  # find the id written by the first one and PATCH (or skip, when unchanged).
  limits_concurrency to: 1, duration: 5.minutes, key: ->(*args) { GoogleCalendarSyncJob.concurrency_key_for(args) }

  def self.concurrency_key_for(args)
    options = args.last.is_a?(Hash) ? args.last : {}
    entry_id = args[1] unless args[1].is_a?(Hash)
    "google-calendar-#{entry_id || options[:google_event_id] || options['google_event_id']}"
  end

  # `action` dit ce qu'on fait, et le reste suit :
  #   "push"    pousser la fiche (création OU mise à jour — l'idempotence vit
  #             dans `google_event_id`) ;
  #   "cancel"  passer l'événement Google en `cancelled` ;
  #   "delete"  le retirer. `google_event_id` et `hub_id` sont passés EN CLAIR
  #             parce que l'entrée Terranova peut avoir disparu entre-temps :
  #             un job qui relit un objet détruit n'a rien à supprimer.
  def perform(action, schedule_entry_id = nil, hub_id: nil, google_event_id: nil)
    case action.to_s
    when "push" then with_entry(schedule_entry_id) { |entry| GoogleCalendar.push_event!(entry, skip_unchanged: true) }
    when "cancel" then with_entry(schedule_entry_id) { |entry| GoogleCalendar.annuler!(entry) }
    when "delete" then delete_item(schedule_entry_id, hub_id, google_event_id)
    else raise ArgumentError, "geste de synchronisation inconnu : #{action.inspect}"
    end
  end

  private

  # L'entrée a pu être détruite entre l'enfilement et l'exécution : ce n'est pas
  # une erreur, c'est une course normale. Le job s'efface.
  def with_entry(id)
    entry = ScheduleEntry.find_by(id: id)
    return if entry.nil?

    yield entry
  end

  # Deux chemins, et le second est celui qui compte : quand l'entrée n'existe
  # plus, on ne peut plus rien lui demander — d'où l'identifiant Google et le
  # hub portés par le job lui-même.
  def delete_item(schedule_entry_id, hub_id, google_event_id)
    entry = ScheduleEntry.find_by(id: schedule_entry_id) if schedule_entry_id
    return GoogleCalendar.delete_item!(entry) if entry

    hub = Hub.find_by(id: hub_id)
    return if hub.nil?

    GoogleCalendar.forget!(hub, google_event_id)
  end
end
