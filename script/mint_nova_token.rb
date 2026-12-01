# Jeton d'API porté par Nova, pour que les pings de retour soient signés d'ELLE.
# L'attribution suit le porteur du jeton : un jeton de Michael ferait signer Michael.
nova = User.nova
abort "User.nova introuvable" if nova.nil?
hub = nova.hubs.first || Hub.first
abort "aucun hub" if hub.nil?
existant = ApiToken.active.find_by(user: nova, name: "Nova — retours")
if existant
  puts "Un jeton « Nova — retours » existe déjà (id #{existant.id}). Le brut n'est lisible qu'à la création."
  puts "Pour en refaire un : existant.revoke! puis relancer."
else
  t = ApiToken.create!(user: nova, hub: hub, name: "Nova — retours", scopes: [ "projecto" ])
  puts "hub    : #{hub.name}"
  puts "porteur: #{nova.display_name} (##{nova.id})"
  puts "JETON  : #{t.raw_token}"
end
