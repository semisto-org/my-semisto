# Administratio — le CLIENT d'une facture vu depuis son formulaire (2026-10-28,
# Michael : « je ne sais pas si son numéro de TVA est défini ; une icône qui me
# le montre, et éditer ce contact dans une modale sans quitter le formulaire »).
#
#   show   → le résumé de facturation (n° de TVA, adresse, email), dans la
#            frame `sales-invoice-buyer` du formulaire ;
#   edit   → ces champs dans une modale (frame `buyer_modal`, hors du
#            formulaire de facture : pas de formulaires imbriqués) ;
#   update → enregistre, rafraîchit le résumé et ferme la modale.
class Administratio::InvoiceBuyersController < Administratio::BaseController
  FIELDS = %i[organisation_name first_name last_name vat_number email street postal_code city country].freeze

  before_action :set_contact, only: %i[edit update]

  def show
    @contact = params[:id].to_s.match?(/\A\d+\z/) ? current_hub.contacts.find_by(id: params[:id]) : nil
    render partial: "administratio/invoice_buyers/summary", locals: { contact: @contact }
  end

  def edit
    render :edit, layout: false
  end

  def update
    if @contact.update(params.require(:contact).permit(*FIELDS))
      render turbo_stream: [
        turbo_stream.replace("sales-invoice-buyer", partial: "administratio/invoice_buyers/summary", locals: { contact: @contact }),
        turbo_stream.update("buyer_modal", "")
      ]
    else
      render :edit, layout: false, status: :unprocessable_content
    end
  end

  private

  def set_contact
    @contact = current_hub.contacts.find(params[:id])
  end
end
