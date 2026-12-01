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
        rappels = mine
        rappels = case params[:status]
        when "completed" then rappels.completed.order(completed_at: :desc)
        when "all" then rappels.ordered
        else rappels.open.ordered
        end
        render json: PersonalReminderResource.new(rappels).serialize
      end

      def show
        render json: PersonalReminderResource.new(@reminder).serialize
      end

      def create
        rappel = mine.create!(reminder_params.except(:completed))
        render json: PersonalReminderResource.new(rappel).serialize, status: :created
      end

      # Par clé présente ; `completed` (booléen) coche ou décoche.
      def update
        attrs = reminder_params
        if attrs.key?(:completed)
          voulu = ActiveModel::Type::Boolean.new.cast(attrs.delete(:completed)) || false
          attrs[:completed_at] = voulu ? (@reminder.completed_at || Time.current) : nil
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

      private

      def mine = PersonalReminder.for_owner(Current.user, Current.hub)

      def set_reminder
        @reminder = mine.find(params[:id])
      end

      def reminder_params
        params.require(:personal_reminder).permit(:title, :due_on, :completed).to_h.symbolize_keys
      end
    end
  end
end
