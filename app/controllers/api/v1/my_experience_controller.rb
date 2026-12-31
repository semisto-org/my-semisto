module Api
  module V1
    # v2 : Semisto Experience dans l'Espace Membre (`ExperienceSpaceScreen`,
    # `ExperienceSessionScreen`), ce que rend `MySemisto::ExperienceController`
    # (`index`, `show`, `email`). Pour MA fiche membre, tous hubs (aucun
    # X-Hub-Id). Sans fiche membre : 404 `no_member` ; pas membre de
    # l'association : 403 `not_a_member`, sauf en prise d'identité ; pas
    # formateur Experience : 404 `not_a_trainer` ; une activité dont je ne suis
    # pas le formateur retenu : 404, jamais 403. Un jeton doit porter `projecto`.
    #
    # L'e-mail groupé part vers d'autres personnes : un geste de l'écran
    # (403 `screen_only` pour un jeton), refusé en prise d'identité, et 10 par
    # heure et par personne, comme la v1.
    class MyExperienceController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_space
      before_action :load_session, only: %i[show email conversation write attendance save_attendance expenses create_expense destroy_expense]
      before_action :load_relay, only: %i[conversation write]
      before_action :require_screen!, only: %i[email write create_expense destroy_expense]
      before_action :refuse_impersonation!, only: %i[email write save_attendance create_expense destroy_expense]
      rate_limit to: 10, within: 1.hour, only: :email, store: MySemisto::CarpoolingParticipants::Cadence, name: "experience-email",
                 by: -> { Current.user&.id || (current_member && "membre-#{current_member.id}") || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("my_semisto.experience.email.too_many")) }
      rate_limit to: 30, within: 1.hour, only: :write, store: MySemisto::CarpoolingParticipants::Cadence, name: "experience-relais",
                 by: -> { Current.user&.id || (current_member && "membre-#{current_member.id}") || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("my_semisto.experience.email.too_many")) }

      def index
        render json: { experience: @space.as_json }
      end

      def show
        render json: { experience_session: ExperienceSessionScreen.new(@proposal).as_json }
      end

      # L'e-mail groupé aux inscrit·es (`ExperienceController#email`) : un e-mail
      # par fil relais (aucun ne voit l'adresse des autres), copie à la coordination.
      def email
        # L'objet part dans un en-tête d'e-mail : une seule ligne, jamais de CR/LF.
        broadcast = @activity.experience_broadcasts.new(hub: @activity.hub, experience_trainer: @proposal.experience_trainer,
                                                        subject: params[:subject].to_s.squish.first(500), body: params[:body].to_s.strip)
        relays = ExperienceBroadcast.recipients(@activity).filter_map { |p| ExperienceRelay.for_participant(p) }
                                    .select { |r| r.participant_email.present? }.uniq(&:participant_email)
        if relays.empty?
          return render_error("nobody", :unprocessable_content, message: I18n.t("my_semisto.experience.email.nobody"))
        end

        broadcast.recipients_count = relays.size
        unless broadcast.save
          return render_error("invalid_email", :unprocessable_content, message: broadcast.errors.full_messages.to_sentence,
                                                                       fields: broadcast.errors.attribute_names.map(&:to_s))
        end

        relays.each { |relay| ExperienceMailer.broadcast(broadcast, relay).deliver_later }
        ExperienceMailer.broadcast(broadcast).deliver_later
        render json: { experience_session: ExperienceSessionScreen.new(@proposal).as_json,
                       notice: I18n.t("my_semisto.experience.email.sent", count: relays.size) }, status: :created
      end

      # Le fil relais avec UN inscrit de cette activité (`ExperienceController#conversation`).
      def conversation
        render json: { experience_conversation: ExperienceConversationScreen.new(@proposal, @relay).as_json }
      end

      # Écrire à cet inscrit par le relais (`#write`) : il reçoit l'e-mail sans voir
      # mon adresse, je ne vois pas la sienne.
      def write
        if @relay.participant_email.blank?
          return render_error("no_email", :unprocessable_content, message: I18n.t("my_semisto.experience.messages.no_email"))
        end

        message = @relay.experience_messages.new(hub: @relay.hub, direction: "to_participant",
                                                 subject: params[:subject].to_s.squish.first(500), body: params[:body].to_s.strip)
        unless message.save
          return render_error("invalid_message", :unprocessable_content, message: message.errors.full_messages.to_sentence,
                                                                         fields: message.errors.attribute_names.map(&:to_s))
        end

        ExperienceMailer.relay(message).deliver_later
        render json: { experience_conversation: ExperienceConversationScreen.new(@proposal, @relay).as_json,
                       notice: I18n.t("my_semisto.experience.messages.sent", name: @relay.participant_name) }, status: :created
      end

      # Les présences, par séance (`ExperienceController#attendance`).
      def attendance
        render json: { experience_attendance: ExperienceAttendanceScreen.new(@proposal).as_json }
      end

      # Cocher les présences (`#save_attendance`) : chaque séance ouverte est
      # réécrite d'après les cases reçues ; une séance à venir ne bouge pas.
      def save_attendance
        screen = ExperienceAttendanceScreen.new(@proposal)
        screen.save!(params[:present])
        render json: { experience_attendance: ExperienceAttendanceScreen.new(@proposal).as_json,
                       notice: I18n.t("my_semisto.experience.attendance.saved") }
      end

      # Mes frais pour cette session (`ExperienceController#expenses`).
      def expenses
        render json: { experience_expenses: ExperienceExpensesScreen.new(@proposal).as_json }
      end

      # Encoder un frais (`#create_expense`) : son justificatif arrive par
      # `POST /direct_uploads` (son `signed_id` dans `document`), image ou PDF de
      # 15 Mo au plus. Un frais « non prévu » prévient la coordination.
      def create_expense
        planned = params[:planned_cost].to_s
        unplanned = planned == "unplanned"
        attrs = params.permit(:name, :supplier, :invoice_date).to_h.symbolize_keys
        attrs[:name] = attrs[:name].to_s.squish.first(120).presence
        attrs[:supplier] = attrs[:supplier].to_s.squish.first(120) # colonne NOT NULL : vide, jamais nil
        expense = Expense.build_experience(proposal: @proposal, attributes: attrs.merge(amount_excl_vat_euros: params[:amount].to_s), unplanned: unplanned)
        label = (@proposal.planned_costs[planned.to_i]&.dig("label") if planned.match?(/\A\d+\z/))
        expense.name = label if expense.name.blank?
        refusal = {}
        refusal["planned_cost"] = t_exp("planned_required") unless unplanned || label
        cents = expense.amount_excl_vat_cents.to_i
        refusal["amount"] = t_exp("amount_required") unless cents.positive?
        refusal["amount"] = t_exp("amount_too_high") if cents > EXPENSE_MAX_CENTS
        refusal["invoice_date"] = t_exp("date_invalid") unless invoice_date_ok?(params[:invoice_date])
        blob = receipt_blob(refusal)
        return refuse_expense(refusal) if refusal.any?

        expense.documents.attach(blob)
        unless expense.save
          return render_error("invalid_expense", :unprocessable_content, message: expense.errors.full_messages.to_sentence,
                                                                         fields: expense.errors.attribute_names.map(&:to_s))
        end

        ExperienceMailer.unplanned_expense(expense).deliver_later if expense.experience_unplanned?
        render json: { experience_expenses: ExperienceExpensesScreen.new(@proposal).as_json, notice: t_exp("created") }, status: :created
      end

      # Retirer un de mes frais (`#destroy_expense`), tant que la comptabilité ne
      # l'a pas traité ; le journal garde la pièce, le motif et mon nom.
      def destroy_expense
        expense = ExperienceExpensesScreen.expenses_of(@proposal).find_by(id: params[:expense_id].to_s[/\A\d+\z/])
        return render_not_found if expense.nil?
        return render_error("locked", :unprocessable_content, message: t_exp("locked")) unless ExperienceExpensesScreen.removable?(expense)

        expense.deletion_reason = I18n.t("finance_audit.deletion.by_trainer")
        expense.journal_actor_name = expense.experience_trainer&.name
        expense.destroy!
        render json: { experience_expenses: ExperienceExpensesScreen.new(@proposal).as_json, notice: t_exp("destroyed") }
      end

      private

      # Le fil d'un inscrit de CETTE activité, encore ouvert ; un autre relais → 404.
      def load_relay
        return if performed?
        @relay = @activity.experience_relays.includes(participant: [ :contact, :recording ]).find_by(id: params[:relay_id].to_s[/\A\d+\z/])
        render_not_found unless @relay&.open?
      end

      def impersonation? = impersonating?

      def t_exp(key) = I18n.t("my_semisto.experience.expenses.#{key}")

      RECEIPT_MAX_BYTES = 15.megabytes
      # Image ou PDF, jugés sur les octets (le SVG, qui porte du script, n'en est pas une).
      RECEIPT_TYPES = %w[image/jpeg image/png image/webp image/gif image/heic image/heif application/pdf].freeze
      # Garde-fous d'un geste d'argent : un frais de plus de 100 000 €, ou daté
      # d'avant 2000 ou de plus d'un an à venir, est une faute de frappe.
      EXPENSE_MAX_CENTS = 100_000 * 100

      def invoice_date_ok?(value)
        return true if value.blank?

        date = Date.iso8601(value.to_s)
        date >= Date.new(2000, 1, 1) && date <= 1.year.from_now.to_date
      rescue Date::Error
        false
      end

      # Le justificatif : un envoi direct à MOI, pas encore attaché ailleurs,
      # image ou PDF de 15 Mo au plus (la borne de la v1).
      def receipt_blob(refusal)
        return refusal["document"] = t_exp("document_required") if params[:document].blank?

        blob = ApiDirectUpload.blob_for!(params[:document], **upload_owner, hub: Current.hub, purpose: "expense_receipt")
        # On relit les octets : ni le type annoncé ni le nom ne font foi (un HTML
        # déclaré image/png se servirait ensuite sous ce type).
        sniffed = ApiDirectUpload.sniffed_type(blob) unless blob.byte_size > RECEIPT_MAX_BYTES
        if ActiveStorage::Attachment.exists?(blob_id: blob.id) || blob.byte_size > RECEIPT_MAX_BYTES ||
           !RECEIPT_TYPES.include?(sniffed)
          return refusal["document"] = t_exp("document_invalid")
        end
        blob.update!(content_type: sniffed) if blob.content_type != sniffed
        blob
      rescue ApiDirectUpload::Refused
        refusal["document"] = t_exp("document_invalid")
      end

      def refuse_expense(refusal)
        render_error("invalid_expense", :unprocessable_content, message: refusal.values.join(" "), fields: refusal.keys)
      end

      def refuse_impersonation!
        return if performed? || !impersonation?
        render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.experience.impersonation_refused"))
      end

      def load_space
        @space = ExperienceSpaceScreen.new(member_actor, impersonation: impersonation?)
        return render_error("no_member", :not_found) if @space.not_found?
        return render_error("not_a_member", :forbidden) unless @space.allowed?
        render_error("not_a_trainer", :not_found) unless @space.trainer?
      end

      def load_session
        @proposal = @space.session_for(params[:id]) or return render_not_found
        @activity = @proposal.project
      end
    end
  end
end
