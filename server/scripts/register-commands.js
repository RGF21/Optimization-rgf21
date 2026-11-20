// Registers the slash commands in your server (instant). Run once, and again after changing commands.
import { REST, Routes } from 'discord.js';
import { loadConfig } from '../src/config.js';
import { commandDefinitions } from '../src/commands.js';

const config = loadConfig();
const rest = new REST({ version: '10' }).setToken(config.discordToken);
const body = commandDefinitions(config);
const res = await rest.put(Routes.applicationGuildCommands(config.discordClientId, config.guildId), { body });
console.log(`Registered ${res.length} commands in guild ${config.guildId}: ${res.map((c) => '/' + c.name).join(', ')}`);
