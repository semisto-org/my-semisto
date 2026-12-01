# 2026-10-28 — les attributs du contrôleur `vat-lookup` (le n° de TVA remplit la
# fiche), posés sur le formulaire d'un contact.
module VatLookupHelper
  LABELS = %i[searching found filled apply not_found unavailable peppol_yes peppol_no].freeze

  def vat_lookup_data
    { controller: "vat-lookup", vat_lookup_url_value: vat_lookup_path,
      vat_lookup_labels_value: LABELS.index_with { |key| t("vat_lookup.#{key}") }.to_json }
  end
end
