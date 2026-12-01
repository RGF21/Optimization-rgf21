import yaml,sys,os,re
class L(yaml.SafeLoader): pass
def multi(loader,suffix,node):
    if isinstance(node,yaml.MappingNode): v=loader.construct_mapping(node,deep=True)
    elif isinstance(node,yaml.SequenceNode): v=loader.construct_sequence(node,deep=True)
    else: v=loader.construct_scalar(node)
    return {'__tag':suffix, **(v if isinstance(v,dict) else {'v':v})}
L.add_multi_constructor('!',multi)
if __name__=='__main__':
    root=sys.argv[1]
    d=yaml.load(open(os.path.join(root,'Configuration/custom.yml'),encoding='utf-8-sig'),Loader=L)
    acts=d['actions']; print('actions',len(acts))
    import xml.etree.ElementTree as E
    conf=E.parse(os.path.join(root,'playbook.conf')).getroot()
    print('version',conf.findtext('Version'),'uid',conf.findtext('UniqueId'),'builds',[s.text for s in conf.find('SupportedBuilds')])
    names={n.text for n in conf.iter('Name')}
    used=set()
    for a in acts:
        o=a.get('option')
        if o: used.add(o)
    print('options used not defined:',used-names)
    for fn in conf.iter('FileName'):
        if not os.path.exists(os.path.join(root,'Images',fn.text+'.png')): print('missing image',fn.text)
    ex=os.path.join(root,'Executables'); miss=set()
    for a in acts:
        if a.get('exeDir'):
            s=' '.join(str(a.get(k,'')) for k in ('exe','command','args'))
            for m in re.findall(r'([A-Za-z0-9_\-]+\.(?:ps1|bat|cmd|reg|pow))',s):
                if not os.path.exists(os.path.join(ex,m)): miss.add(m)
    print('missing refs:',miss)
    nolog=[a for a in acts if a['__tag'] not in ('writeStatus:','status:') and a.get('errorAction')!='Log']
    print('actions without errorAction Log:',len(nolog))
