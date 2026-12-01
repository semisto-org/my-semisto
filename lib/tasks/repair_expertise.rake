namespace :my_semisto do
  # Réparation du bug d'import « expertise en un seul tag » (Michael 2026-07-10) :
  # l'extraction legacy livrait le jsonb en TEXTE brut → 310 fiches prod avec
  # `expertise` = chaîne JSON au lieu d'un tableau. Idempotent : ne touche que les
  # valeurs jsonb de type string ; les fiches corrigées à la main (déjà array)
  # sont laissées intactes. La normalisation vit sur le modèle (Member#expertise=).
  #
  # Epic #355 P6 — extrait tel quel de l'ancien lib/tasks/my_semisto.rake (supprimé
  # avec le backfill portal_enabled devenu obsolète) : cette réparation, elle, reste
  # d'actualité et indépendante du gate My Semisto.
  desc "Répare les expertise stockées en chaîne JSON (import legacy) → tableaux de tags."
  task repair_expertise: :environment do
    broken = Member.where("jsonb_typeof(expertise) = 'string'")
    puts "Fiches à réparer (expertise = chaîne) : #{broken.count}"
    repaired = 0
    emptied = 0
    broken.find_each do |m|
      m.expertise = m[:expertise] # jsonb string → String Ruby ; le setter normalise
      m.save!(validate: false)
      m.expertise.empty? ? emptied += 1 : repaired += 1
    end
    puts "Réparées avec tags : #{repaired} · vidées ([] stringifié) : #{emptied}"
    puts "Restantes en chaîne : #{Member.where("jsonb_typeof(expertise) = 'string'").count} (attendu : 0)"
  end
end
