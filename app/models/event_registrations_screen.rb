# v2 : les inscriptions publiques d'un événement, côté équipe, ce que rendent
# en v1 la section « Inscriptions » de la fiche (`schedule_entries/registrations/_section`)
# et la page du pointage (`schedule_entries/registrations#index`, `_check_in_row`) :
# - l'état du formulaire (ouvert, fermé et pourquoi), le lien public, la bascule
#   « Fermer / Rouvrir » (absente quand l'événement est annulé ou passé, comme en v1) ;
# - les inscriptions actives (nom, e-mail, téléphone saisi comme au pointage v1,
#   réponses aux champs personnalisés, date, présence pointée), et les désinscriptions ;
# - les compteurs du pointage, les adresses de « Copier les e-mails » et le
#   message de remerciement prérempli.
# Sans formulaire, `form` est nul et `can_open` dit si « Ouvrir les inscriptions
# publiques » s'offre (pas sur un événement annulé, comme le menu v1).
class EventRegistrationsScreen
  URLS = Rails.application.routes.url_helpers

  def initialize(recording, public_url:, impersonation: false)
    @recording = recording
    @entry = recording.recordable
    @form = @entry.registration_form
    @public_url = public_url
    @impersonation = impersonation
  end

  def as_json(*)
    actives = @form ? @form.active_registrations.order(:last_name, :first_name, :id).to_a : []
    {
      event: {
        id: @recording.id,
        title: @recording.title.to_s,
        url: URLS.schedule_entry_path(@recording),
        hub_id: @recording.bucket&.hub_id,
        cancelled: @entry.cancelled?
      },
      form: @form && form_json,
      can_open: @form.nil? && !@entry.cancelled?,
      impersonation: @impersonation,
      registrations: actives.map { registration_json(_1) },
      cancelled: @form ? @form.registrations.cancelled.map { cancelled_json(_1) } : [],
      counts: {
        total: actives.size,
        present: actives.count(&:checked_in?),
        excused: actives.count(&:excused?),
        to_thank: actives.count(&:thankable?)
      },
      emails: @form ? @form.emails_for_copy : "",
      thanks: {
        default_subject: I18n.t("event_registrations.thanks.default_subject", event: @recording.title),
        default_body: I18n.t("event_registrations.thanks.default_body", event: @recording.title)
      }
    }
  end

  private

  def form_json
    reason = @form.closed_reason
    {
      enabled: @form.enabled?,
      open: @form.open?,
      closed_reason: reason&.to_s,
      status_label: reason ? I18n.t("event_registrations.section.closed.#{reason}") : I18n.t("event_registrations.section.open"),
      can_toggle: !reason.in?(%i[cancelled over]),
      public_url: @public_url.call(@form.token),
      # L'éditeur React (`/app/events/:id/registration-form`), dans le hub de l'événement.
      edit_url: "/app/events/#{@recording.id}/registration-form?hub=#{@recording.bucket.hub_id}",
      phone_shown: @form.phone_shown?,
      fields: @form.fields.map { |f| { id: f["id"], label: f["label"] } }
    }
  end

  def registration_json(reg)
    {
      id: reg.id,
      full_name: reg.full_name,
      email: reg.email,
      # Le téléphone saisi reste montré même si le formulaire ne le demande plus,
      # comme la ligne de pointage v1.
      phone: reg.phone,
      answers: @form.fields.map { |f| { field_id: f["id"], label: f["label"], text: reg.answer_text(f) } },
      registered_label: I18n.l(reg.created_at.in_time_zone, format: "%-d %b, %Hh%M"),
      attendance: reg.attendance,
      checked_in_label: reg.checked_in_at && I18n.l(reg.checked_in_at.in_time_zone, format: "%Hh%M")
    }
  end

  def cancelled_json(reg)
    { id: reg.id, full_name: reg.full_name, email: reg.email, cancelled_label: I18n.l(reg.cancelled_at.in_time_zone, format: "%-d %b") }
  end
end
