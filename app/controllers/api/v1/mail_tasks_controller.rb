module Api
  module V1
    # A task created from an email. It leads back to the conversation, and the
    # conversation shows it to those who may open it.
    class MailTasksController < MailBaseController
      before_action :require_screen!, only: :create
      before_action(only: :create) { render_error("impersonation_refused", :forbidden) if impersonating? }

      # GET /mail/task-places
      def places = render(json: { places: tasks.places })

      # GET /mail/task-people?place=
      def people = render(json: { people: tasks.people(params.require(:place)) })

      # POST /mail/conversations/:id/tasks {title, place, due_on?, assignee_id?}
      def create
        conversation = space.conversations.find(params[:id])
        return render_error("title_missing", :unprocessable_content) if params[:title].blank?

        task = tasks.create!(conversation, title: params[:title], place: params[:place], due_on: params[:due_on], assignee_id: params[:assignee_id],
                                           link: "#{request.base_url}/ouvrir/mail/#{conversation.id}")
        render json: { task: space.task(task) }, status: :created
      rescue TodoComposer::NotProjectMembers
        render_error("not_a_member", :unprocessable_content)
      end

      rescue_from(MailTasks::Refused, Project::ReadOnlyAccess) { render_error("place_refused", :unprocessable_content) }

      private

      def tasks = MailTasks.new(Current.user, current_hub)
    end
  end
end
