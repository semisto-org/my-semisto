# Bilan Academy (2026-10-07) — reprise du drapeau `registration_income` sur les
# recettes qui matérialisent des inscriptions déjà comptées par leurs paiements.
#
#   bin/rails academio:registration_revenues                          # SIMULATION — n'écrit rien
#   bin/rails academio:registration_revenues IDS=150,161,162          # + ces recettes (liste validée)
#   CONFIRM=oui-marquer bin/rails academio:registration_revenues IDS=…  # écrit
#
# Deux sources :
#   • AUTOMATIQUE — les recettes créées par les gestes d'encaissement
#     (`Transaction#reconcile_with_payment!`, `StripeLedger`) avant que ceux-ci ne
#     posent le drapeau : catégorie « Formations », libellé « Inscription — … »
#     (= `Payment#description`) ;
#   • MANUELLE — `IDS`, la liste relue par Michael (factures legacy, recettes
#     globales « N inscriptions via Punchpass »…) : rien d'heuristique là-dedans.
# Le drapeau ne touche ni le montant ni la ventilation : seul le bilan Academy
# le lit, pour ne pas compter ces inscriptions deux fois.
namespace :academio do
  desc "Marque les recettes d'inscriptions (simulation ; CONFIRM=oui-marquer pour écrire)"
  task registration_revenues: :environment do
    write = ENV["CONFIRM"] == "oui-marquer"
    ids    = ENV["IDS"].to_s.split(",").map(&:strip).reject(&:empty?).map(&:to_i)

    auto   = Revenue.where(registration_income: false, category: "Formations")
                    .where("name LIKE ? OR name LIKE ?", "Inscription \u2014 %", "Inscription : %")
    manual = Revenue.where(id: ids)
    abort("IDS inconnus : #{(ids - manual.pluck(:id)).join(', ')}") if manual.size != ids.uniq.size

    targets = (auto.to_a + manual.to_a).uniq.sort_by(&:id)
    puts "[academio:registration_revenues] #{write ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'}"
    puts
    targets.each do |r|
      source = ids.include?(r.id) ? "liste" : "auto "
      projects = r.allocations.map(&:project_id).join(",").presence || "—"
      already = r.registration_income? ? " (déjà marquée)" : ""
      puts format("  %s  R%-5d %s  %10.2f €  projet %-8s %s%s",
                  source, r.id, r.date || "—", r.total_incl_vat_cents.to_i / 100.0, projects, r.name, already)
    end
    puts
    puts "#{targets.size} recette(s), #{format('%.2f', targets.sum { |r| r.total_incl_vat_cents.to_i } / 100.0)} € TTC"

    if write
      Revenue.where(id: targets.map(&:id)).update_all(registration_income: true, updated_at: Time.current)
      puts "→ marquées."
    else
      puts "→ relire la liste, puis : CONFIRM=oui-marquer bin/rails academio:registration_revenues IDS=…"
    end
  end
end
