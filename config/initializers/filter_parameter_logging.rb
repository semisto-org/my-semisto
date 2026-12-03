# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc
]

# ISC-1560 (relecture de sécurité, PR #1407) — le code de connexion à 6 chiffres
# (`LoginCodesController#verify`). Regex ANCRÉE : `:code` en symbole filtrerait
# par sous-chaîne, et masquerait aussi `postal_code`, qui n'a rien de secret.
Rails.application.config.filter_parameters += [ /\Acode\z/ ]

# v2 (C9) : la recherche du journal des e-mails (`q`, une adresse) ne va pas
# dans les journaux du serveur. Regex ANCRÉE, pour ne masquer que `q`.
Rails.application.config.filter_parameters += [ /\Aq\z/ ]
