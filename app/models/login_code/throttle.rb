# Le magasin des `rate_limit` de LoginCodesController.
#
# En production, c'est `Rails.cache` (Solid Cache, partagé entre processus) —
# exactement ce que `rate_limit` prendrait par défaut. Mais en test, `Rails.cache`
# est un `:null_store` qui ne retient rien : la garde par IP y serait intestable,
# et une erreur comme deux déclarations qui partagent la même clé (relecture de
# sécurité, PR #1407) passerait inaperçue. Ce délégué laisse un test poser un
# `MemoryStore` le temps d'un cas, sans rien changer pour la production.
class LoginCode
  module Throttle
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end
end
