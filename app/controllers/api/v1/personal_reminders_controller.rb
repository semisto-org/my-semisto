module Api
  module V1
    # 2026-10-27 — les rappels personnels de « Mes tâches » par jeton : ceux du
    # PORTEUR, dans le hub du jeton, et rien d'autre. Un identifiant qui n'est
    # pas à lui répond 404, comme à l'écran.
    class PersonalRemindersController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :set_reminder, only: %i[show update destroy move]

      # `status` : open (défaut) · completed · all.
      def index
        reminders = mine
        reminders = case params[:status]
        when "completed" then reminders.completed.order(completed_at: :desc)
        when "all" then reminders.ordered
        else reminders.open.ordered
        end
        render json: PersonalReminderResource.new(reminders).serialize
      end

      def show
        render json: PersonalReminderResource.new(@reminder).serialize
      end

      def create
        reminder = mine.create!(reminder_params.except(:completed))
        render json: PersonalReminderResource.new(reminder).serialize, status: :created
      end

      # Par clé présente ; `completed` (booléen) coche ou décoche.
      def update
        attrs = reminder_params
        if attrs.key?(:completed)
          wanted = ActiveModel::Type::Boolean.new.cast(attrs.delete(:completed)) || false
          attrs[:completed_at] = wanted ? (@reminder.completed_at || Time.current) : nil
        end
        @reminder.update!(attrs)
        render json: PersonalReminderResource.new(@reminder).serialize
      end

      def destroy
        @reminder.destroy!
        head :no_content
      end

      # 2026-10-28 — le geste « Ranger » de « Mes tâches » (`TaskMove`) : le rappel
      # naît en to-do dans la destination, assignée au porteur, et s'efface.
      # `destination` : « list:<id du recording liste ou groupe> » ou
      # « project:<id> » (les tâches libres du projet). 201 + la to-do.
      def move
        todo = TaskMove.new(user: Current.user, hub: Current.hub)
                       .file_reminder!(@reminder, params.require(:destination))
        render json: RecordingResource.new(todo).serialize, status: :created
      rescue TaskMove::Refused
        render_error("invalid_destination", :unprocessable_content)
      end

      # Un fichier des détails qui n'est pas celui du porteur dans ce hub.
      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content, field: "notes")
      end

      private

      def mine = PersonalReminder.for_owner(Current.user, Current.hub)

      def set_reminder
        @reminder = mine.find(params[:id])
      end

      def reminder_params
        attrs = params.require(:personal_reminder).permit(:title, :due_on, :completed, :notes).to_h.symbolize_keys
        if attrs.key?(:notes)
          attrs[:notes] = RichBodyWithAttachments.resolve(attrs[:notes].to_s, user: Current.user, hub: Current.hub,
                                                        existants: RichBodyWithAttachments.sgids_of(@reminder&.notes))
        end
        attrs
      end
    end
  end
end
