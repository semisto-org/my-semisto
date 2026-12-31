# ISC-965 — relire et rejouer la reprise « Nom » → « Prénom » / « Nom ».
#
# `rapport` ne touche à RIEN : c'est la relecture, celle qu'on colle dans la PR
# et celle qu'on lance avant de corriger un cas tordu à l'écran. `reprise` pose
# le découpage, et ne repasse jamais sur une ligne déjà renseignée — la rejouer
# après une correction manuelle est donc sans effet, par construction.
namespace :users do
  namespace :noms do
    desc "Relit le découpage « Nom » → « Prénom » / « Nom » sans rien écrire"
    task rapport: :environment do
      puts UserNameBackfill.to_text(UserNameBackfill.rapport)
    end

    desc "Applique (ou rejoue) la reprise « Nom » → « Prénom » / « Nom » — idempotente"
    task reprise: :environment do
      rows = UserNameBackfill.perform!
      puts UserNameBackfill.to_text(rows)
      puts "\n#{rows.count { |l| l.etat == 'repris' }} compte(s) repris sur #{rows.size}."
    end
  end
end
