module HubSettings
  # « Reassign someone's to-dos » — leur écran d'Adminland, en deux temps :
  # on choisit de QUI, puis on voit COMBIEN avant de valider.
  class ReassignmentsController < BaseController
    def new
      @people = current_hub.users.par_nom
      @projects = current_hub.projects.active.where(is_template: false).includes(:pole).order(:name)
      @person = @people.find_by(id: params[:person_id])
      @project = @projects.find_by(id: params[:project_id])
      # L'écran React (`/app/hub/settings/reassign`) reprend la personne et le projet déjà choisis : ceux que la garde
      # a retrouvés dans le hub, jamais ceux de la requête (nil : le paramètre tombe).
      return if redirige_vers_react(person_id: @person&.id, project_id: @project&.id)

      @counts = build(action: "unassign").counts if @person
    end

    def create
      @people = current_hub.users.par_nom
      @projects = current_hub.projects.active.where(is_template: false).includes(:pole).order(:name)
      @person = @people.find_by(id: params[:person_id])
      @project = @projects.find_by(id: params[:project_id])

      reassignment = build(action: params[:mass_action], target: @people.find_by(id: params[:target_id]))
      unless reassignment.valid?
        @counts = @person ? build(action: "unassign").counts : nil
        flash.now[:alert] = t("ui.reassign_invalid")
        return render :new, status: :unprocessable_content
      end

      touches = reassignment.apply!
      redirect_to hub_settings_root_path,
                  notice: t("ui.reassign_done", count: touches.values.sum, person: @person.display_name)
    end

    private

    def build(action:, target: nil)
      MassReassignment.new(hub: current_hub, person: @person, project: @project,
                           action: action, target: target, actor: Current.user)
    end
  end
end
