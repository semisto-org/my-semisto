module Api
  module V1
    module Projects
      # The planned costs of an Academy session, one by one, from its « Budget »
      # tab (2026-12-24). They are the lines of the price calculator
      # (`Academio::BudgetLineForm`). Same guard as the calculator, project membership,
      # and the right to write in the project.
      class BudgetLinesController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_activity

        def create
          form = ::Academio::BudgetLineForm.new(@activity)
          answer(form, form.create(line_params), :created)
        end

        def update
          form = ::Academio::BudgetLineForm.new(@activity)
          answer(form, form.update(params[:id], line_params), :ok)
        end

        def destroy
          ::Academio::BudgetLineForm.new(@activity).destroy(params[:id])
          head :no_content
        end

        private

        def set_activity
          return if performed?

          @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
          raise Project::ReadOnlyAccess, @activity unless @activity.writable_by?(Current.user)
        end

        # Only someone who works in Administratif picks a contact of the hub; the
        # others type the supplier's name.
        def line_params
          fields = ::Academio::BudgetLineForm::FIELDS
          fields -= [ :supplier_contact_id ] unless Current.user.granted?("administratio", hub: current_hub)
          params.permit(*fields)
        end

        def answer(form, saved, status)
          return render(json: { budget_line: AcademySessionBudgetResource.line(form.line) }, status: status) if saved

          render_error("invalid", :unprocessable_content, messages: form.errors.values, fields: form.errors)
        end
      end
    end
  end
end
