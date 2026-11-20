// Official links for the beginner fresh-Windows-install guide (website + Discord).
// Checked on 18 Nov 2026 (Europe/Luxembourg): each URL is official and is not a 404.
// Intel and Epic Games pages are behind bot protection (HTTP 403 from some networks)
// but the pages themselves exist; we do not use any URL that returned 404.
export const FRESH_LINKS = {
  // Microsoft Media Creation Tool (language-neutral URLs redirect to the local page).
  win11: 'https://www.microsoft.com/software-download/windows11',
  win10: 'https://www.microsoft.com/software-download/windows10',
  // Official clean install / boot-from-USB steps (create the USB, boot it, wipe Disk 0).
  reinstall: 'https://support.microsoft.com/windows/deployment/install-upgrade/reinstall-windows-with-the-installation-media',
  // NVIDIA driver finder (this URL redirects to the current official drivers page).
  nvidia: 'https://www.nvidia.com/Download/index.aspx',
  nvidiaApp: 'https://www.nvidia.com/en-us/software/nvidia-app/',
  // AMD graphics + auto-detect (also finds Ryzen chipset drivers).
  amd: 'https://www.amd.com/en/support/download/drivers.html',
  // Official AMD chipset download/install article (the old /chipset-drivers.html URL is a 404).
  amdChipset: 'https://www.amd.com/en/resources/support-articles/faqs/CHIPSET-INSTALL.html',
  // Intel Driver & Support Assistant: chipset, graphics and other Intel drivers.
  intel: 'https://www.intel.com/content/www/us/en/support/detect.html',
  steam: 'https://store.steampowered.com/about/',
  epic: 'https://store.epicgames.com/en-US/download',
  discordDl: 'https://discord.com/download',
  rgf21Install: 'https://rgf21.com/install',
  rgf21Download: 'https://rgf21.com/download',
  rgf21Guide: 'https://rgf21.com/fresh-install',
  rgf21Discord: 'https://discord.gg/sCunFwvr5',
  // #open-a-ticket in the RGF21 Discord (guild 1565275272763277323).
  ticketHelp: 'https://discord.com/channels/1565275272763277323/1572267673809715263',
};
