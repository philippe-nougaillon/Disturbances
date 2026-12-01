const defaultTheme = require('tailwindcss/defaultTheme')

module.exports = {
  content: [
    './app/helpers/**/*.rb',
    './app/javascript/**/*.js',
    './app/views/**/*.{erb,haml,html,slim}'
  ],
  // « collapse » est ici le composant daisyUI de la page « Gares en direct ». Sans cette ligne, Tailwind
  // (depuis la 3.3) génère son propre utilitaire .collapse { visibility: collapse }, qui masque ces blocs.
  blocklist: ['collapse'],
  theme: {
    extend: {
      fontFamily: {
        sans: ['Inter var', ...defaultTheme.fontFamily.sans],
      },
    },
  },
  plugins: [
    require('@tailwindcss/forms'),
    require('@tailwindcss/aspect-ratio'),
    require('@tailwindcss/typography'),
  ]
}
