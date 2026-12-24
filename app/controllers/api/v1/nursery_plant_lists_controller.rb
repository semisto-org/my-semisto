module Api
  module V1
    # Publishing the nursery's plant list (`Nursery::PlantList`) for the current
    # hub: PUT /nursery/plant_list, hub admins. The whole list is sent each time;
    # members read it on the « Pépinière » page (`MyNurseryController`).
    class NurseryPlantListsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_api_admin!

      def update
        list = ::Nursery::PlantList.new(hub: Current.hub, name: params[:name].to_s, published_on: params[:published_on],
                                        contact_email: params[:contact_email].to_s, sections: sections_param)
        if params[:contact_member_id].present?
          list.contact_member = Member.where(id: MemberEnrollment.where(hub: Current.hub).select(:member_id)).find_by(id: params[:contact_member_id])
          return render_error("contact_member_not_found", :unprocessable_content) unless list.contact_member
        end
        return render_error("invalid", :unprocessable_content, message: list.errors.full_messages.to_sentence) unless list.save

        render json: { plant_list: { id: list.id, name: list.name, published_on: list.published_on, plants_count: list.plants_count } }, status: :created
      end

      private

      def sections_param
        sections = params[:sections]
        return nil unless sections.is_a?(Array) && sections.all?(ActionController::Parameters)

        sections.map { |section| section.permit(:name, :price_note, plants: %i[name variety latin quantity status note]).to_h }
      end
    end
  end
end
