# v2 : l'onglet « E-mails » d'une session Academy, lu comme l'écran v1
# `participant_lists/emails#index`, dans le même ordre :
#
#   1. les e-mails ÉCRITS aux participant·es, et le rattrapage de qui s'est
#      inscrit après un envoi ;
#   2. le JOURNAL des e-mails automatiques et manuels (le filtre se fait à
#      l'écran, sur le journal complet servi ici) ;
#   3. la MATRICE « qui a reçu quoi », sur le journal complet ;
#   4. CE QUI VA PARTIR, séance par séance, avec l'état des réglages du type,
#      calculé par la règle du job (`AcademyLifecycleEmailsJob`), jamais recopiée.
#
# LECTURE PURE. Les dates arrivent déjà dites en français (`*_label`), avec le
# même format que la v1, à côté de leur valeur ISO.
class AcademySessionEmailsResource
  PATHS = Rails.application.routes.url_helpers

  class << self
    def call(page, scope:, lecture:, user:)
      list = page.list
      activity = page.activity
      recs = scope.active.where(recordable_type: "Participant", parent_id: list.id)
                  .includes(recordable: :contact).order(:created_at).to_a
      by_participant = recs.index_by(&:recordable_id)
      deliveries = AcademyEmailDelivery.where(participant_id: by_participant.keys)
      type = activity.training_type

      {
        academy_session_emails: {
          id: list.id,
          entete: entete(page),
          can_write: !lecture,
          write_url: lecture ? nil : "/app/academy/sessions/#{list.id}/messages/new",
          messages: activity.training_messages.recent_first.includes(:author, :recipients).map { |m| message_row(list, m) },
          catch_ups: catch_ups(activity, by_participant),
          journal: journal(list, deliveries, by_participant, recs),
          matrix: matrix(list, deliveries, recs),
          upcoming: upcoming(activity, type, scope, user)
        }
      }
    end

    def message(page, message, lecture:)
      delivered = message.recipients.reject(&:excluded).sort_by { |r| [ r.catch_up ? 1 : 0, r.participant.contact&.display_name.to_s ] }
      {
        academy_session_message: {
          id: message.id,
          entete: entete(page),
          emails_url: "/app/academy/sessions/#{page.list.id}/emails",
          can_retry: !lecture && message.failed?,
          subject: message.subject,
          status: message.status,
          status_label: status_label(message),
          by: I18n.t("training_messages.show.by", name: message.author&.full_name, date: email_time(message.sent_at || message.created_at)),
          error: message.error.presence,
          from: I18n.t("training_messages.show.from_#{message.channel || 'pending'}"),
          mode: I18n.t("training_messages.modes.#{message.recipients_mode}"),
          cc: message.cc_addresses,
          files: message.files.map { |f| { name: f.filename.to_s, url: PATHS.rails_blob_path(f, disposition: "attachment", only_path: true) } },
          body_html: message.body.to_s,
          delivered: delivered.map do |r|
            { name: r.participant.contact&.display_name, email: r.email,
              catch_up: (I18n.t("training_messages.show.catch_up", date: I18n.l(r.sent_at.to_date, format: :long_day)) if r.catch_up && r.sent_at) }
          end,
          excluded: message.recipients.select(&:excluded).filter_map { |r| r.participant.contact&.display_name }
        }
      }
    end

    # Le formulaire « Écrire aux participant·es » (v1 `participant_lists/messages#new`) :
    # à qui (les inscriptions vivantes, cochées d'office ; sans adresse, visibles
    # mais pas cochables), comment (Cci ou visibles, animateur·rices en Cc), avec
    # quels fichiers (documents de la session, et ceux de l'email d'où l'on repart).
    # `source` : un email d'une autre session de la même activité, déjà filtré par
    # `TrainingMessage.reusable_for` ; son corps et ses pièces jointes préremplissent.
    def form(page, source:, reusable:)
      activity = page.activity
      list = page.list
      candidates = ::Academio::TrainingMessages.recipients_for(activity)
      facilitators = activity.facilitators.select { |c| c.email.present? }
      {
        academy_session_message_form: {
          id: list.id,
          entete: entete(page),
          emails_url: "/app/academy/sessions/#{list.id}/emails",
          channel: I18n.t(GmailAcademy::Config.available? ? "training_messages.new.channel_gmail" : "training_messages.new.channel_app"),
          candidates: candidates.map do |c|
            { registration_id: c.recording.id, name: c.name, email: c.email, checked: c.emailable? }
          end,
          recipients_hint: I18n.t("training_messages.new.recipients_hint"),
          modes: TrainingMessage::RECIPIENTS_MODES.map do |mode|
            { value: mode, label: I18n.t("training_messages.modes.#{mode}"), hint: I18n.t("training_messages.modes.#{mode}_hint") }
          end,
          facilitators: facilitators.map { |c| { name: c.display_name, email: c.email } },
          subject_placeholder: I18n.t("training_messages.new.subject_placeholder", activity: activity.name),
          body_placeholder: I18n.t("training_messages.new.body_placeholder"),
          footer_hint: I18n.t("training_messages.new.footer_hint", url: MySemisto::Routing.activity_url(activity.id)),
          max_bytes: TrainingMessage::MAX_ATTACHMENTS_BYTES,
          files_hint: I18n.t("training_messages.new.files_hint", max: TrainingMessage::MAX_ATTACHMENTS_BYTES / 1.megabyte),
          documents: TrainingDocuments.for(activity).select { |d| d.file.attached? && d.recording }.map do |d|
            { id: d.recording.id, name: d.name, size: d.file.byte_size, size_label: taille(d.file.byte_size) }
          end,
          reusable: reusable.map { |m| { id: m.id, label: reuse_label(m) } },
          source: source && {
            id: source.id,
            subject: source.subject,
            body_html: source.body.body&.to_html.to_s,
            recipients_mode: source.recipients_mode,
            reused_from: I18n.t("training_messages.new.reused_from", subject: source.subject, session: source.project.name,
                                                                     date: reuse_date(source)),
            files: source.files.blobs.map { |b| { id: b.id, name: b.filename.to_s, size: b.byte_size, size_label: taille(b.byte_size) } }
          }
        }
      }
    end

    private

    def reuse_date(m) = I18n.l((m.sent_at || m.created_at).to_date, format: :long_day)

    def reuse_label(m) = I18n.t("training_messages.new.reuse_option", subject: m.subject, session: m.project.name, date: reuse_date(m))

    def taille(bytes) = ActiveSupport::NumberHelper.number_to_human_size(bytes, locale: :fr)

    def entete(page)
      { session: AcademySessionResource.session(page), onglets: AcademySessionResource.onglets(page, false),
        reglages: "/app/academy/sessions/#{page.list.id}/settings" }
    end

    def email_time(time) = time && I18n.l(time.in_time_zone, format: :training_email)

    def status_label(m)
      return I18n.t("training_messages.statuses.sent_via", channel: I18n.t("training_messages.channels.#{m.channel}")) if m.sent?

      I18n.t("training_messages.statuses.#{m.status}")
    end

    def message_row(list, m)
      count = m.recipients.count { |r| !r.excluded }
      {
        id: m.id, subject: m.subject, status: m.status, status_label: status_label(m),
        meta: I18n.t("training_messages.index.meta", date: email_time(m.sent_at || m.created_at), author: m.author&.full_name,
                     count: count, mode: I18n.t("training_messages.modes_short.#{m.recipients_mode}")),
        url: "/app/academy/sessions/#{list.id}/messages/#{m.id}"
      }
    end

    # Qui s'est inscrit après un envoi, et ce qu'il a manqué. `registration_id` est
    # le recording du participant, celui que `POST /participants/{id}/catch_up_messages` prend.
    def catch_ups(activity, by_participant)
      ::Academio::TrainingMessages.missed_by(activity).filter_map do |participant, msgs|
        rec = by_participant[participant.id] or next
        { registration_id: rec.id, name: participant.contact&.display_name, count: msgs.size,
          missed: I18n.t("training_messages.catch_up.missed", count: msgs.size, subjects: msgs.map { |m| "« #{m.subject} »" }.to_sentence),
          send_label: I18n.t("training_messages.catch_up.send", count: msgs.size) }
      end
    end

    def registration_url(list, rec) = "/app/academy/sessions/#{list.id}/registrations/#{rec.id}"

    def kind_label(kind) = I18n.t("training.emails.kinds.#{kind}", default: kind.humanize)

    def journal(list, deliveries, by_participant, recs)
      rows = deliveries.includes(schedule_entry: :recording).recent_first.filter_map do |d|
        rec = by_participant[d.participant_id] or next
        {
          id: d.id, sent_at: d.sent_at&.iso8601, sent_at_label: email_time(d.sent_at),
          registration_id: rec.id, name: rec.recordable.contact.display_name, url: registration_url(list, rec),
          kind: d.kind, kind_label: kind_label(d.kind), seance: class_session_label(d.schedule_entry), manual: d.manual
        }
      end
      {
        kinds: AcademyEmailDelivery::KINDS.map { |k| { value: k, label: kind_label(k) } },
        participants: recs.map { |rec| { id: rec.id, name: rec.recordable.contact.display_name } },
        rows: rows
      }
    end

    def class_session_label(entry)
      return nil if entry.nil?

      entry.recording&.title.presence || entry.starts_at&.in_time_zone&.strftime("%d/%m/%Y")
    end

    # Le DERNIER envoi par (participant, type), sur le journal complet : une
    # matrice qui suivrait un filtre mentirait sur ce que la personne a reçu.
    def matrix(list, deliveries, recs)
      last = {}
      deliveries.order(:sent_at).pluck(:participant_id, :kind, :sent_at).each { |pid, kind, at| last[[ pid, kind ]] = at }
      {
        kinds: AcademyEmailDelivery::KINDS.map { |k| { value: k, label: kind_label(k), short: I18n.t("training.emails.kinds_short.#{k}", default: kind_label(k)) } },
        rows: recs.map do |rec|
          { registration_id: rec.id, name: rec.recordable.contact.display_name, url: registration_url(list, rec),
            cells: AcademyEmailDelivery::KINDS.map { |k| (at = last[[ rec.recordable_id, k ]]) && { sent_at: at.iso8601, label: email_time(at) } } }
        end
      }
    end

    def upcoming(activity, type, scope, user)
      replaced = ::Academio::LifecycleEmails.reminder_replaced?(activity)
      enabled = TrainingType::EMAIL_KINDS.index_with { |k| AcademyLifecycleEmailsJob.type_allows?(type, k) }
      enabled["reminder"] = false if replaced
      off = ->(k) { k == "reminder" && replaced ? I18n.t("training.emails.replaced_by_workflow") : I18n.t("training.emails.disabled") }
      sessions = scope.active.where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
                      .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                      .where("COALESCE(se.ends_at, se.starts_at) >= ?", Time.current.beginning_of_day)
                      .order(Arel.sql("se.starts_at ASC")).preload(:recordable).to_a
      {
        # Le lien vers le type n'existe que pour qui peut l'ouvrir : jamais un lien mort.
        type: type && { name: type.name, url: (user&.granted?("academio") ? "/app/academy/types/#{type.id}" : nil) },
        settings: TrainingType::EMAIL_KINDS.map { |k| { kind: k, label: kind_label(k), enabled: enabled[k], off: (off.(k) unless enabled[k]) } },
        hint: I18n.t("training.emails.upcoming_hint", lead: AcademyLifecycleEmailsJob::REMINDER_LEAD_DAYS),
        sessions: sessions.map do |rec|
          entry = rec.recordable
          reminder = AcademyLifecycleEmailsJob.reminder_date_for(entry)
          back = AcademyLifecycleEmailsJob.feedback_date_for(entry)
          cells = [ [ "reminder", reminder ], [ "balance", reminder ], [ "feedback", back ] ].map do |kind, date|
            label = if !enabled[kind] then off.(kind)
            elsif date then I18n.l(date, format: :long_day)
            else I18n.t("training.emails.session_undated")
            end
            { kind: kind, date: (date.iso8601 if enabled[kind] && date), label: label }
          end
          { id: rec.id, label: ApplicationController.helpers.training_document_session_option(rec), cells: cells }
        end
      }
    end
  end
end
