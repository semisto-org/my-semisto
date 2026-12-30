module MySemisto
  # Semisto Experience (2026-10-08) — L'ESPACE DU FORMATEUR dans My Semisto.
  #
  #   index → ses sessions retenues (à venir, passées), ses propositions en
  #           cours, et son lien pour proposer sur une autre date ;
  #   show  → une session : inscrits (noms seulement, jamais leurs coordonnées),
  #           jauge, documents (sur la fiche activité existante) et email groupé ;
  #   email → l'email groupé aux inscrits, copie à formations@semisto.org ;
  #   conversation / write → le fil relais avec UN inscrit (étape 4) : le
  #           formateur lui écrit sans voir son adresse, et relit les échanges ;
  #   attendance / save_attendance → les présences, par séance (étape 5) ;
  #   expenses / create_expense / destroy_expense → ses frais, avec
  #           justificatif ; un frais « non prévu » alerte la coordination.
  #
  # Les droits sont résolus LIVE : le membre est formateur d'une session si un
  # de ses contacts (member_id ou email, tous hubs) porte la proposition RETENUE
  # de cette session. Une session qui n'est pas la sienne → 404, jamais 403.
  class ExperienceController < BaseController
    before_action :require_asbl_member!
    before_action :load_session, only: %i[show email conversation write attendance save_attendance
                                          expenses create_expense destroy_expense]
    before_action :load_relay, only: %i[conversation write]

    rate_limit to: 10, within: 1.hour, only: :email,
      with: -> { redirect_to my_semisto_path("/experience/#{params[:activity_id]}"), alert: t("my_semisto.experience.email.too_many") }
    rate_limit to: 30, within: 1.hour, only: :write,
      with: -> { redirect_to my_semisto_path("/experience/#{params[:activity_id]}"), alert: t("my_semisto.experience.email.too_many") }

    def index
      trainers = ExperienceTrainer.for_member(current_member).includes(:hub, :contact)
      raise ActiveRecord::RecordNotFound if trainers.empty?

      return if redirige_vers_react

      @trainers = trainers.to_a
      @propose_urls = @trainers.to_h { |t| [ t.id, propose_url(t) ] }
      proposals = ExperienceProposal.where(experience_trainer_id: @trainers.map(&:id))
                                    .includes(:project, experience_slot: :training_location).to_a
      selected = proposals.select { |p| p.selected? && p.project }
      today = Date.current
      @upcoming = selected.select { |p| p.experience_slot.date >= today }.sort_by { |p| p.experience_slot.date }
      @past = selected.select { |p| p.experience_slot.date < today }.sort_by { |p| p.experience_slot.date }.reverse
      @pending = proposals.select(&:submitted?).sort_by { |p| p.experience_slot.date }
      @counts = @upcoming.to_h { |p| [ p.project_id, ExperienceBroadcast.recipient_emails(p.project).size ] }
    end

    def show
      return if redirige_vers_react(id: @activity.id)

      load_registrants
      @broadcasts = @activity.experience_broadcasts.recent_first.limit(20)
      @broadcast = ExperienceBroadcast.new
      load_feedbacks
      # Le décompte (étape 7) : visible dès le jour de l'activité, ou dès l'annulation.
      if @slot.date <= Date.current || @proposal.cancelled?
        @statement = Experience::Statement.new(@proposal)
        @structure = Structure.default_for(@activity.hub)
      else
        # Avant le jour : la rentabilité selon le nombre d'inscrits.
        @projections = Experience::Statement.new(@proposal).projections(@registrants.size) unless @proposal.cancelled?
      end
    end

    def email
      @broadcast = @activity.experience_broadcasts.new(hub: @activity.hub, experience_trainer: @proposal.experience_trainer,
                                                       subject: params.dig(:experience_broadcast, :subject),
                                                       body: params.dig(:experience_broadcast, :body))
      relays = ExperienceBroadcast.recipients(@activity).filter_map { |p| ExperienceRelay.for_participant(p) }
                                  .select { |r| r.participant_email.present? }.uniq(&:participant_email)
      if relays.empty?
        return redirect_to(my_semisto_path("/experience/#{@activity.id}"), alert: t("my_semisto.experience.email.nobody"))
      end

      @broadcast.recipients_count = relays.size
      if @broadcast.save
        relays.each { |relay| ExperienceMailer.broadcast(@broadcast, relay).deliver_later }
        ExperienceMailer.broadcast(@broadcast).deliver_later
        redirect_to my_semisto_path("/experience/#{@activity.id}"), notice: t("my_semisto.experience.email.sent", count: relays.size)
      else
        load_registrants
        load_feedbacks
        @broadcasts = @activity.experience_broadcasts.recent_first.limit(20)
        flash.now[:alert] = @broadcast.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    def conversation
      return if redirige_vers_react(id: @activity.id, relais: @relay.id)

      @messages = @relay.experience_messages.chronological.last(100)
      @message = ExperienceMessage.new
    end

    def write
      @message = @relay.experience_messages.new(hub: @relay.hub, direction: "to_participant",
                                                subject: params.dig(:experience_message, :subject),
                                                body: params.dig(:experience_message, :body).to_s.strip)
      if @relay.participant_email.blank?
        redirect_to my_semisto_path("/experience/#{@activity.id}/messages/#{@relay.id}"), alert: t("my_semisto.experience.messages.no_email")
      elsif @message.save
        ExperienceMailer.relay(@message).deliver_later
        redirect_to my_semisto_path("/experience/#{@activity.id}/messages/#{@relay.id}"), notice: t("my_semisto.experience.messages.sent", name: @relay.participant_name)
      else
        @messages = @relay.experience_messages.chronological.last(100)
        flash.now[:alert] = @message.errors.full_messages.to_sentence
        render :conversation, status: :unprocessable_entity
      end
    end

    def attendance
      return if redirige_vers_react(id: @activity.id)

      load_attendance
    end

    def save_attendance
      load_attendance
      checked = Array(params[:present]).to_set
      ActiveRecord::Base.transaction do
        @entries.select { |e| attendance_open?(e) }.each do |entry|
          @participants.each do |participant|
            record = Attendance.find_or_initialize_by(schedule_entry: entry, participant: participant)
            record.present = checked.include?("#{entry.id}-#{participant.id}")
            record.save! if record.new_record? || record.changed?
          end
        end
      end
      redirect_to my_semisto_path("/experience/#{@activity.id}/attendance"), notice: t("my_semisto.experience.attendance.saved")
    end

    def expenses
      return if redirige_vers_react_sauf_ancienne(id: @activity.id)

      load_expenses
      @expense = Expense.new(invoice_date: @slot.date)
    end

    def create_expense
      attrs = params.fetch(:expense, {}).permit(:name, :supplier, :invoice_date, :amount_excl_vat_euros, :planned_cost)
      planned = attrs.delete(:planned_cost).to_s
      file = params.dig(:expense, :document)
      @expense = Expense.build_experience(proposal: @proposal, attributes: attrs.to_h.symbolize_keys, unplanned: planned == "unplanned")
      @expense.name = [ @expense.name, planned_label(planned) ].compact_blank.uniq.join(" · ") if @expense.name.blank?
      @expense.errors.add(:base, t("my_semisto.experience.expenses.amount_required")) unless @expense.amount_excl_vat_cents.to_i.positive?
      if file.blank?
        @expense.errors.add(:base, t("my_semisto.experience.expenses.document_required"))
      elsif file.size > 15.megabytes || !file.content_type.to_s.match?(%r{\A(image/|application/pdf\z)})
        @expense.errors.add(:base, t("my_semisto.experience.expenses.document_invalid"))
      end
      @expense.errors.add(:base, t("my_semisto.experience.expenses.planned_required")) if planned.blank?

      if @expense.errors.none? && @expense.valid?
        @expense.documents.attach(file)
        @expense.save!
        ExperienceMailer.unplanned_expense(@expense).deliver_later if @expense.experience_unplanned?
        redirect_to my_semisto_path("/experience/#{@activity.id}/expenses"), notice: t("my_semisto.experience.expenses.created")
      else
        errors = @expense.errors.full_messages
        load_expenses
        flash.now[:alert] = errors.to_sentence
        render :expenses, status: :unprocessable_entity
      end
    end

    # Un frais se retire tant que la comptabilité ne l'a pas traité.
    def destroy_expense
      expense = trainer_expenses.find(params[:expense_id])
      if expense.status == "processing" && expense.reconciled_transactions.none?
        # Audit comptable 2026-10-20 — la dépense est déjà numérotée : le journal
        # garde la pièce, le motif et le nom du formateur.
        expense.deletion_reason = t("finance_audit.deletion.by_trainer")
        expense.journal_actor_name = expense.experience_trainer&.name
        expense.destroy!
        redirect_to my_semisto_path("/experience/#{@activity.id}/expenses"), notice: t("my_semisto.experience.expenses.destroyed")
      else
        redirect_to my_semisto_path("/experience/#{@activity.id}/expenses"), alert: t("my_semisto.experience.expenses.locked")
      end
    end

    private

    # Le lien de proposition vit sur l'app principale, PAS sur l'hôte du portail
    # (my.semisto.org), où `/experience/…` est capté par cet espace-ci. Même
    # dérivation que les liens des emails (cf. MembershipController).
    def propose_url(trainer)
      Rails.application.routes.url_helpers.public_experience_url(trainer.token, **ActionMailer::Base.default_url_options)
    end

    def load_session
      @proposal = ExperienceProposal.where(status: "selected", project_id: params[:activity_id].to_i,
                                           experience_trainer_id: ExperienceTrainer.for_member(current_member).select(:id))
                                    .includes(:project, experience_slot: :training_location).first
      raise ActiveRecord::RecordNotFound unless @proposal&.project

      @activity = @proposal.project
      @slot = @proposal.experience_slot
    end

    # Les séances de la session et ses inscrits vivants ; une présence se coche
    # à partir du jour de la séance.
    def load_attendance
      @entries = Recording.active.where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                          .preload(:recordable).map(&:recordable).sort_by { |e| e.starts_at || Time.current }
      @participants = ExperienceBroadcast.recipients(@activity).sort_by { |p| p.contact&.nom_civil.to_s.downcase }
      @present = Attendance.where(schedule_entry: @entries, participant: @participants, present: true)
                           .pluck(:schedule_entry_id, :participant_id).to_set
    end

    def attendance_open?(entry) = entry.starts_at.present? && entry.starts_at.to_date <= Date.current
    helper_method :attendance_open?

    def trainer_expenses
      Expense.where(experience_trainer_id: @proposal.experience_trainer_id, project_id: @activity.id)
    end

    def load_expenses
      @expenses = trainer_expenses.includes(documents_attachments: :blob).order(:created_at).to_a
      @planned_costs = @proposal.planned_costs
    end

    def planned_label(value)
      return nil if value.blank? || value == "unplanned"

      @proposal.planned_costs[value.to_i]&.dig("label")
    end

    # Le fil d'un inscrit de CETTE session ; un autre relais → 404.
    def load_relay
      @relay = @activity.experience_relays.includes(participant: [ :contact, :recording ]).find(params[:relay_id])
      raise ActiveRecord::RecordNotFound unless @relay.open?
    end

    # Les inscrits vivants, par leur NOM seulement (décision Michael 2026-10-07 :
    # le formateur les joint par la messagerie relais et l'email groupé, jamais
    # en direct), chacun avec son fil relais.
    # Les avis des participants, sans leur nom (2026-10-19).
    def load_feedbacks
      @feedbacks = SessionFeedback.joins(:recording).merge(Recording.active)
                                  .where(recordings: { bucket_id: @activity.id }).order(created_at: :desc).to_a
    end

    def load_registrants
      @registrants = ExperienceBroadcast.recipients(@activity)
                                        .filter_map { |p| (relay = ExperienceRelay.for_participant(p)) && [ p.contact&.nom_civil.to_s, relay ] }
                                        .sort_by { |name, _| name.downcase }
      ids = @registrants.map { |_, r| r.id }
      @message_counts = ExperienceMessage.where(experience_relay_id: ids).group(:experience_relay_id).count
      @last_inbound = ExperienceMessage.where(experience_relay_id: ids, direction: "to_trainer").group(:experience_relay_id).maximum(:created_at)
    end
  end
end
