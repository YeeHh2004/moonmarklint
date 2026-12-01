// Metadata only, frozen from DavidAnson/markdownlint v0.42.2 (MIT).
import rules from '../node_modules/markdownlint/lib/rules.mjs';
import {writeFileSync, mkdirSync} from 'node:fs';
const metadata=rules.map(r=>({id:r.names[0],aliases:r.names.slice(1),tags:r.tags,description:r.description}));
if(metadata.length!==53) throw new Error('Unexpected upstream rule registry');
mkdirSync(new URL('../docs/',import.meta.url),{recursive:true});
writeFileSync(new URL('../docs/rules.json',import.meta.url),JSON.stringify(metadata,null,2)+'\n');
const literal=JSON.stringify;
writeFileSync(new URL('../registry.mbt',import.meta.url),`// Rule names/descriptions/tags adapted from markdownlint 0.42.2, MIT. See NOTICE.\n///|\n/// The 53 active built-in rules in the frozen compatibility target.\npub fn rules() -> Array[RuleInfo] {\n  [\n${metadata.map(r=>`    { id: ${literal(r.id)}, aliases: ${literal(r.aliases)}, tags: ${literal(r.tags)}, description: ${literal(r.description)} },`).join('\n')}\n  ]\n}\n`);
