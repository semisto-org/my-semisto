module Academio
  # 2026-10-24 — LES EMAILS ÉCRITS AUX PARTICIPANT·ES d'une session : qui les
  # reçoit, comment ils partent, et le rattrapage de qui arrive après.
  #
  #   • `recipients_for(project)` — les personnes proposées dans le formulaire :
  #     les inscriptions VIVANTES (confirmées et inscrites ; ni liste d'attente,
  #     ni annulées), une ligne par personne, cochées d'office ;
  #   • `compose!` — crée le message, ses lignes de destinataires (reçu / décoché)
  #     et met l'envoi en file ;
  #   • `deliver!` — l'envoi lui-même (dans le job), par Gmail ou par l'app ;
  #   • `missed_by(project)` / `catch_up!` — LE RATTRAPAGE : une inscription
  #     vivante qui n'a AUCUNE ligne face à un message envoyé l'a manqué ; on le
  #     lui renvoie, à elle seule, avec son adresse de connexion dans le pied.
  module TrainingMessages
    # Le nom d'expéditeur, celui que la boîte de formations@ montre déjà.
    SENDER_NAME = "Semisto Academy".freeze
    LIVE_STATUSES = %w[confirmed registered].freeze

    Candidate = Struct.new(:participant, :recording, :name, :email, :status, keyword_init: true) do
      def emailable? = email.present?
    end

    module_function

    # Les inscriptions vivantes, une par adresse : deux inscriptions qui partagent
    # une adresse (un couple) ne reçoivent qu'un exemplaire.
    def recipients_for(project)
      recs = Recording.active.where(recordable_type: "Participant", bucket_id: project.id)
                      .preload(recordable: :contact).order(:created_at).to_a
      recs.filter_map do |rec|
        participant = rec.recordable
        next unless participant&.status.in?(LIVE_STATUSES)

        Candidate.new(participant: participant, recording: rec, name: participant.contact&.display_name,
                      email: participant.contact&.email.to_s.strip.downcase.presence, status: participant.status)
      end
    end

    # Les adresses des animateur·rices de la session (contacts du hub).
    def facilitator_addresses(project)
      project.facilitators.filter_map { |c| c.email.to_s.strip.downcase.presence }.uniq
    end

    # Crée et met en file. `participant_ids` : les personnes COCHÉES (ids de
    # Participant). Les autres candidats sont journalisés `excluded` — on ne
    # leur proposera pas de rattrapage, on les a laissés de côté exprès.
    def compose!(project:, author:, attributes:, participant_ids:, cc_facilitators:, files: [])
      candidates = recipients_for(project)
      chosen = Array(participant_ids).map(&:to_i).to_set
      message = project.training_messages.new(hub: project.hub, author: author, **attributes)
      message.cc_addresses = cc_facilitators ? facilitator_addresses(project) : []
      Array(files).compact_blank.each { |file| message.files.attach(file) }

      seen = Set.new
      candidates.each do |c|
        picked = chosen.include?(c.participant.id) && c.emailable? && seen.add?(c.email)
        message.recipients.build(participant: c.participant, email: c.email, excluded: !picked)
      end
      message.errors.add(:base, :no_recipient) if message.recipients.none? { |r| !r.excluded }
      return message if message.errors.any?
      return message unless message.save

      TrainingMessageDeliveryJob.perform_later(message.id)
      message
    end

    # ── L'ENVOI ────────────────────────────────────────────────────────────────
    # Un seul message, comme depuis Gmail. Adresses visibles : À = tout le monde.
    # Cci : À = formations@, tout le monde en copie cachée.
    def deliver!(message)
      emails = message.recipients.reject(&:excluded).map(&:email).compact.uniq
      inbox = TrainingMessageMailer::ACADEMY_INBOX
      to, bcc = message.bcc? ? [ [ inbox ], emails ] : [ emails, [] ]
      send_one!(message, to: to, cc: message.cc_addresses, bcc: bcc) do |channel, gmail_id, note|
        now = Time.current
        message.update!(status: "sent", channel: channel, gmail_message_id: gmail_id, sent_at: now, error: note)
        message.recipients.where(excluded: false).update_all(sent_at: now, updated_at: now)
      end
    # Un échec est NOTÉ sur le message (l'écran le montre, avec « Réessayer »)
    # et jamais relancé tout seul : un envoi à moitié parti, rejoué par le job,
    # arriverait deux fois chez les participant·es.
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { training_message_id: message.id })
      message.update_columns(status: "failed", error: e.message.truncate(500), updated_at: Time.current)
    end

    # ── LE RATTRAPAGE ─────────────────────────────────────────────────────────
    # { Participant => [TrainingMessage…] } : ce que chaque inscription vivante
    # n'a jamais reçu, dans l'ordre d'envoi.
    def missed_by(project)
      # Les emails du workflow ont leur propre rattrapage (`WorkflowRunner`).
      messages = project.training_messages.sent.written.order(:sent_at).to_a
      return {} if messages.empty?

      seen = TrainingMessageRecipient.where(training_message_id: messages.map(&:id))
                                     .pluck(:training_message_id, :participant_id).to_set
      recipients_for(project).select(&:emailable?).each_with_object({}) do |c, missed|
        list = messages.reject { |m| seen.include?([ m.id, c.participant.id ]) }
        missed[c.participant] = list if list.any?
      end
    end

    # Renvoie à UNE personne ce qu'elle a manqué : un email par message, à elle
    # seule, son adresse de connexion rappelée dans le pied. Synchrone, et
    # chaque envoi est journalisé avant le suivant — un échec à mi-chemin laisse
    # le reste proposé au prochain clic.
    def catch_up!(project, participant)
      email = participant.contact&.email.to_s.strip.downcase.presence or return 0
      missed = missed_by(project)[participant] || []
      missed.count do |message|
        send_one!(message, to: [ email ], cc: [], bcc: [], login_email: email) do |_channel, _id, _note|
          message.recipients.create!(participant: participant, email: email, catch_up: true, sent_at: Time.current)
        end
        true
      end
    end

    # Écarte le rattrapage : la personne est journalisée « décochée » face à ce
    # qu'elle a manqué, et l'écran ne le lui propose plus.
    def dismiss_catch_up!(project, participant)
      (missed_by(project)[participant] || []).each do |message|
        message.recipients.create!(participant: participant, email: participant.contact&.email, excluded: true)
      end
    end

    # Le canal : Gmail de formations@ quand le jeton est là (il signe pour
    # semisto.org, et le message rejoint ses Envoyés) ; sinon le mailer de l'app,
    # avec formations@ en copie — sans quoi la coordination n'en aurait aucune
    # trace. Un REFUS de Google (jeton révoqué, droit manquant) n'a rien envoyé :
    # on repasse par l'app et on le note. Une panne réseau, elle, a pu envoyer :
    # on ne double pas, l'envoi est marqué en échec et se relance à la main.
    def send_one!(message, to:, cc:, bcc:, login_email: nil)
      note = nil
      if GmailAcademy::Config.available?
        begin
          mail = TrainingMessageMailer.compose(message, to: to, cc: cc, bcc: bcc, login_email: login_email,
                                               from: sender(GmailAcademy::Config.sender)).message
          gmail_id = GmailAcademy.deliver!(mail)
          return yield("gmail", gmail_id, nil)
        rescue GmailAcademy::ApiError => e
          raise if e.code.blank?

          note = I18n.t("training_messages.gmail_fallback", error: e.message.truncate(300))
        end
      end
      inbox = TrainingMessageMailer::ACADEMY_INBOX
      cc_app = (cc + [ inbox ]).uniq - to
      TrainingMessageMailer.compose(message, to: to, cc: cc_app, bcc: bcc, login_email: login_email,
                                    from: sender(app_address)).deliver_now
      yield("mailer", nil, note)
    end

    def sender(address) = ActionMailer::Base.email_address_with_name(address, SENDER_NAME)

    def app_address
      from = ENV.fetch("MAILER_FROM", "from@example.com")
      Mail::Address.new(from).address
    rescue Mail::Field::ParseError
      from
    end
  end
end
