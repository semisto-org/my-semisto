module Api
  module V1
    # v2 : les listes cherchées d'Administratif (Client, Fournisseur, Projet),
    # pour les cellules, les formulaires et le filtre « Projet ventilé » des
    # Dépenses et des Recettes. Ce que l'écran proposait en entier, dans le
    # hub courant seulement, mais à la demande (`Administratio::SearchedChoices`).
    #
    # Même garde que les écrans : le scope `administratio`.
    class MyAdministrationChoicesController < Administratio::BaseController
      def contacts
        render json: { contacts: ::Administratio::SearchedChoices.contacts(current_hub, params[:q]) }
      end

      # v1 : « créer un fournisseur à la volée » depuis le formulaire (#390,
      # `Administratio::ContactSearchesController#create`) : une saisie libre
      # désigne une organisation du hub courant, éditable ensuite dans Contacto.
      def create_contact
        label = params[:label].to_s.squish
        return render json: { error: { code: "invalid", messages: [ "Le nom est obligatoire." ] } }, status: :unprocessable_entity if label.blank?

        contact = current_hub.contacts.create!(kind: "organisation", organisation_name: label.first(200))
        render json: { contact: { key: contact.id.to_s, label: contact.display_name.to_s } }, status: :created
      end

      # « Cette dépense était-elle prévue ? » (2026-12-24): the planned costs of an
      # Academy session still open, for an expense put on it. `expense_id`: the one
      # being edited, whose own share does not count; the line it already pays stays
      # in the list. Any other project has nothing planned: an empty list.
      def budget_lines
        project = current_hub.projects.find(params[:project_id])
        return render(json: { budget_lines: [] }) unless project.academy?

        expense = current_hub.expenses.find_by(id: params[:expense_id]) if params[:expense_id].present?
        kept = expense&.allocations&.filter_map { |a| a.budget_line_id if a.project_id == project.id }
        rows = ::Academio::SessionBudget.new(project, except_expense: expense).open_lines(keep: kept)
        render json: { budget_lines: rows.map { |r|
          { id: r.id, label: r.label, planned_cents: r.planned_cents, real_cents: r.real_cents, remaining_cents: r.remaining_cents,
            supplier: r.line.supplier, supplier_contact_id: r.line.supplier_contact_id }
        } }
      end

      # « Ventiler sur »: the Academy activities and the design projects, all at
      # once; the screen searches in them.
      def allocation_targets = render(json: { allocation_targets: targets.as_json })

      # Says which project of the hub a map of Terranova is the accounts of.
      def link_map
        project = current_hub.projects.find_by!(id: params[:project_id], kind: "design")
        targets.link!(params[:map_id], project)
        render json: { allocation_targets: targets.as_json }
      end

      def projects
        allocated = params[:allocated].presence_in(::Administratio::SearchedChoices::ALLOCATIONS.keys)
        render json: { groups: ::Administratio::SearchedChoices.projects(current_hub, params[:q], allocated: allocated) }
      end

      private

      def targets = ::Administratio::AllocationTargets.new(hub: current_hub, user: Current.user)
    end
  end
end
