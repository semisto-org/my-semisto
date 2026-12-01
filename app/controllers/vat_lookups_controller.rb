# 2026-10-28 — un n° de TVA → nom, adresse du siège (VIES) et présence sur Peppol
# (Recommand), pour remplir une fiche contact pendant la saisie
# (`vat_lookup_controller.js`). Lecture seule, données publiques ; il faut quand
# même être connecté (`ApplicationController`).
class VatLookupsController < ApplicationController
  def show
    data = VatLookup.call(params[:vat])
    return head :unprocessable_entity unless data
    render json: data
  end
end
