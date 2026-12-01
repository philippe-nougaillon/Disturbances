# Be sure to restart your server when you modify this file.

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += [
  :passw, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn
]

# Ce qui est demandé à l'assistant et ce qu'il a répondu ne s'écrit ni dans le journal ni dans les mails d'erreur.
Rails.application.config.filter_parameters += [:question, :history]

