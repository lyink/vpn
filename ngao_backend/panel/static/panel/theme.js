try { document.documentElement.dataset.theme = localStorage.getItem('theme') || 'dark'; } catch (e) { /* Stays dark */ }
