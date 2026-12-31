module Api
  module V1
    module Projects
      # The moments of an Academy session's programme, from its « Déroulement » tab,
      # and the switch that shows it to participants. Same guard as the planned costs:
      # project membership, and the right to write in the project.
      class ProgramItemsController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_activity

        def create
          save(@activity.session_program_items.new, :created)
        end

        def update
          save(@activity.session_program_items.find(params[:id]), :ok)
        end

        def destroy
          @activity.session_program_items.find(params[:id]).destroy!
          head :no_content
        end

        # PATCH /projects/:project_id/program {shared}
        def share
          return render_error("invalid", :unprocessable_content, fields: { shared: "required" }) unless params.key?(:shared)

          @activity.update!(program_shared: ActiveModel::Type::Boolean.new.cast(params[:shared]) || false)
          render json: { program: { shared: @activity.program_shared } }
        end

        # POST /projects/:project_id/program/move_day {from, to}: the dates of the
        # session moved, a whole day follows with everything it holds.
        def move_day
          from, to = [ :from, :to ].map { |k| Date.iso8601(params[k].to_s) }
          moved = @activity.session_program_items.where(day: from).update_all(day: to, updated_at: Time.current)
          render json: { moved: moved }
        rescue Date::Error
          render_error("invalid", :unprocessable_content, fields: { to: I18n.t("session_program.errors.day") })
        end

        private

        def set_activity
          return if performed?

          @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
          raise Project::ReadOnlyAccess, @activity unless @activity.writable_by?(Current.user)
        end

        def save(item, status)
          item.assign_attributes(params.permit(:day, :starts, :ends, :title, facilitator_ids: []))
          if params.key?(:details)
            item.details = RichBodyWithAttachments.resolve(params[:details].to_s, user: Current.user, hub: Current.hub,
                                                         existants: RichBodyWithAttachments.sgids_of(item.details))
          end
          if item.save
            people = @activity.hub.contacts.where(id: item.facilitator_ids).index_by(&:id).values_at(*item.facilitator_ids).compact
            render json: { program_item: AcademySessionProgramResource.item(item, people) }, status: status
          else
            fields = item.errors.group_by_attribute.transform_values { |errors| errors.first.message }
            render_error("invalid", :unprocessable_content, messages: fields.values, fields: fields)
          end
        end
      end
    end
  end
end
