namespace :terranova do
  desc "Generate a VAPID keypair for Web Push (paste into Hatchbox ENV)"
  task vapid: :environment do
    require "openssl"
    require "base64"

    key = OpenSSL::PKey::EC.generate("prime256v1")
    public_b64 = Base64.urlsafe_encode64(key.public_key.to_octet_string(:uncompressed), padding: false)
    private_hex = key.private_key.to_s(16).rjust(64, "0")
    private_b64 = Base64.urlsafe_encode64([ private_hex ].pack("H*"), padding: false)

    puts "VAPID_PUBLIC_KEY=#{public_b64}"
    puts "VAPID_PRIVATE_KEY=#{private_b64}"
  end
end

namespace :nova do
  # ISC-623 (#779) — sème « Comment fonctionne Terranova » en savoir GLOBAL.
  # Rejouable sans risque : la ligne est identifiée par son titre, et son corps
  # est réécrit depuis `NovaSeedSkills::CATALOGUE`. C'est aussi le chemin de
  # pose en production, où aucun écran n'existe encore pour les savoirs globaux.
  desc "Sème les savoirs GLOBAUX de Nova (idempotent) — « Comment fonctionne Terranova »"
  task seed_skills: :environment do
    NovaSeedSkills.seed!.each do |r|
      state = { created: "créé", updated: "mis à jour", unchanged: "inchangé" }.fetch(r.state)
      puts "#{state} — « #{r.skill.title} » (##{r.skill.id}, #{r.skill.plain_body.length} caractères, global)"
    end
  end
end
