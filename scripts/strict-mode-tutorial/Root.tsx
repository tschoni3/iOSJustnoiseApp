import {AbsoluteFill, Composition, Sequence, Easing, interpolate, useCurrentFrame, useVideoConfig} from "remotion";

type Step = [string, string, string[], number[]];
const classic: Step[] = [
  ["Open Shortcuts","Tap Automation, then +.",["Automation","+"],[0,1]],
  ["Choose App","Select App from the list.",["Time of Day","App","Airplane Mode"],[1]],
  ["Choose Settings","Tap Choose and select Settings.",["Choose","Settings","Done"],[0,1]],
  ["When it opens","Select Is Opened.",["Is Opened","Is Closed"],[0]],
  ["Run automatically","Tap Run Immediately, then Next.",["Run Immediately","Next"],[0,1]],
  ["Start blank","Create a blank automation.",["New Blank Automation","My Shortcuts"],[0]],
  ["Add the action","Add this JustNoise action and save.",["⌕   Protect iOS Settings","Protect iOS Settings","Done"],[1,2]],
];
const blue = "#0061cc";
function Tutorial({steps}: {steps: Step[]}) {
  const {fps} = useVideoConfig();
  const time = useCurrentFrame() / fps;
  const i = Math.floor(time / 3);
  const t = time % 3;
  const [heading, hint, rows, hits] = steps[i];
  const phase = (t / 3 * hits.length) % 1;
  const hit = hits[Math.floor(t / 3 * hits.length)];
  const tap = Math.pow(Math.sin(Math.PI * phase), 2);
  return <AbsoluteFill style={{background:"#eff0f5",fontFamily:"-apple-system, Arial, sans-serif",color:"#141416",padding:48}}>
    <div style={{display:"flex",gap:9}}>{steps.map((_,k)=>
      <div key={k} style={{height:8,flex:1,borderRadius:6,background:k<i?"#1b1b1d":"#d7d8df"}}>
        <div style={{height:8,background:"#1b1b1d",width:k===i?t/3*100+"%":0,borderRadius:6}}/>
      </div>)}</div>
    <div style={{fontWeight:700,fontSize:53,letterSpacing:-1.6,marginTop:53}}>{heading}</div>
    <div style={{fontSize:41,marginTop:14,lineHeight:1.16,height:134,color:"#464750"}}>{hint}</div>
    <div style={{position:"relative",borderRadius:36,overflow:"hidden",background:"white",boxShadow:"0 8px 26px #1820440a"}}>
      {rows.map((row,j)=>{
        const focus=hit===j;
        const phrase = row.startsWith("When   ");
        return <div key={j} style={{height:122,padding:"0 30px",display:"flex",alignItems:"center",
          borderTop:j?"2px solid #eeeff4":"none",fontSize:40,whiteSpace:"pre",
          fontWeight:focus?600:450,background:focus?"#dceaff":"white",
          color:focus?blue:row==="JustNoise"?"#646470":"#19191b"}}>
          {phrase ? row.split("   ").map((word,k)=><span key={k} style={{padding:"8px 10px",color:k===1||k===3?blue:"#19191b",background:k%2?"#c5dfff":"transparent",borderRadius:14}}>{word}</span>):row}
        </div>;
      })}
      {hit!==undefined && <div style={{position:"absolute",left:612,top:61+hit*122,width:74,height:74,borderRadius:100,transform:"translate(-50%,-50%) scale("+(1.15-.4*tap)+")",opacity:tap,background:"#007aff35",border:"5px solid "+blue}}/>}
    </div>
  </AbsoluteFill>;
}
// The imported automation is enabled from the Library, without opening the editor.
const accent = "#199aff";
const clamp = {extrapolateLeft:"clamp", extrapolateRight:"clamp"} as const;
const ease = {...clamp, easing:Easing.bezier(.28,.08,.2,1)};

function Back() {
  return <div style={{position:"absolute",left:36,top:36,width:98,height:98,display:"grid",placeItems:"center",
    borderRadius:60,background:"#222225",boxShadow:"0 0 0 2px #353539"}}>
    <svg width="48" height="56" viewBox="0 0 48 56"><path d="M34 7L13 28L34 49" stroke="white" fill="none" strokeLinecap="round" strokeWidth="7" strokeLinejoin="round"/></svg>
  </div>;
}

function Library() {
  const {fps} = useVideoConfig();
  const t = useCurrentFrame()/fps;
  return <AbsoluteFill style={{background:"black",translate:interpolate(t,[2,2.4],[0,-180],ease)+"px 0"}}>
    <div style={{position:"absolute",left:42,top:34,fontSize:73,fontWeight:700,letterSpacing:-2}}>Library</div>
    <div style={{position:"absolute",top:146,left:36,width:728,borderRadius:43,background:"#1e1e20",overflow:"hidden"}}>
      {["All Shortcuts","Share Sheet","Apple Watch","Gallery","Automation"].map((item,i)=>
        <div key={item} style={{display:"flex",alignItems:"center",padding:"0 35px",gap:25,height:95,boxSizing:"border-box",
          fontSize:40,opacity:i===4?1:.45,borderTop:i?"2px solid #343438":"none",background:i===4?"#102f4c":"transparent"}}>
          <svg width="48" height="48" viewBox="0 0 48 48" stroke={accent} fill="none" strokeWidth="3.2" strokeLinecap="round" strokeLinejoin="round">
            {i===0?<path d="M6 17H42V42H6ZM10 10H38M14 4H34"/>:
             i===1?<path d="M15 17H7V43H41V17H33M24 28V4M15 13L24 4L33 13"/>:
             i===2?<path d="M15 10L17 2H31L33 10M15 38L17 46H31L33 38M17 10H31Q37 10 37 16V32Q37 38 31 38H17Q11 38 11 32V16Q11 10 17 10Z"/>:
             i===3?<path d="M5 5H19V19H5ZM29 5H43V19H29ZM5 29H19V43H5ZM29 29H43V43H29Z"/>:
             <><circle cx="24" cy="22" r="18"/><path d="M14 18L24 26L34 16M11 36L8 43H40L37 36"/></>}
          </svg>
          {item}<div style={{marginLeft:"auto",color:"#a1a1aa",fontSize:50}}>›</div>
        </div>)}
    </div>

  </AbsoluteFill>;
}

function NoiseIcon() {
  return <div style={{width:57,height:57,borderRadius:15,background:"black",display:"grid",placeItems:"center",margin:23}}>
    <svg width="49" height="49" viewBox="0 0 60 60"><path fill="white" d="M56 3C30 2 4 17 2 38C0 61 38 61 54 41Q65 25 49 22C43 21 27 27 25 33Q24 39 40 33C30 45 12 45 14 33Q18 14 56 3Z"/></svg>
  </div>;
}

function Automation() {
  const {fps} = useVideoConfig();
  const t = useCurrentFrame()/fps;
  const zoom = interpolate(t,[.55,1.22],[1,1.11],ease);
  const on = interpolate(t,[2,2.26],[0,1],ease);
  return <AbsoluteFill style={{background:"black",translate:interpolate(t,[0,.4],[804,0],ease)+"px 0"}}>
    <Back/>
    <div style={{position:"absolute",left:35,top:176,fontSize:73,fontWeight:700,letterSpacing:-2}}>Automation</div>
    <div style={{position:"absolute",left:65,top:322,fontSize:35,fontWeight:600}}>Personal</div>
    <div style={{position:"absolute",top:393,left:58,width:684,height:230,background:"#1e1e20",borderRadius:43,scale:zoom,
      boxShadow:"0 0 0 3px rgba(48,209,88,"+on*.64+")"}}>
      <div style={{display:"flex",alignItems:"center",position:"absolute",left:34,top:9,height:86,gap:12}}>
        <div style={{color:"#202022",background:"#aaaab0",borderRadius:13,fontSize:38,textAlign:"center",width:54,lineHeight:"54px"}}>↗</div>
        <div style={{color:"#aaaab0",fontSize:41,marginRight:-22}}>→</div><NoiseIcon/>
      </div>
      <div style={{position:"absolute",left:34,top:110,fontSize:38,letterSpacing:-1.3,fontWeight:550}}>When Settings is opened</div>
      <div style={{position:"absolute",left:34,top:163,fontSize:29,color:"#babac1"}}>Protect iOS Settings</div>
      <div style={{position:"absolute",left:526,top:79,width:130,height:72,borderRadius:50,background:"#57575b",outline:"5px solid rgba(71,171,255,"+interpolate(t,[.64,1.02,1.97,2.23],[0,1,1,0],clamp)+")",outlineOffset:9}}>
        <AbsoluteFill style={{background:"#30d158",opacity:on,borderRadius:50}}/>
        <div style={{position:"absolute",left:6+58*on,top:6,width:60,height:60,borderRadius:60,background:"white",boxShadow:"0 2px 5px #0003"}}/>
      </div>
    </div>

  </AbsoluteFill>;
}

function Modern() {
  const {fps} = useVideoConfig();
  return <AbsoluteFill style={{background:"black",color:"white",fontFamily:"-apple-system, Arial, sans-serif"}}>
    <Sequence name="Library" durationInFrames={Math.round(2.4*fps)}><Library/></Sequence>
    <Sequence name="Enable the Settings automation" from={2*fps} durationInFrames={4*fps}><Automation/></Sequence>
  </AbsoluteFill>;
}
const Classic=()=> <Tutorial steps={classic}/>;
export const RemotionRoot=()=> <>
  <Composition id="Strict27" component={Modern} width={800} height={800} fps={24} durationInFrames={144}/>
  <Composition id="Strict" component={Classic} width={800} height={800} fps={24} durationInFrames={classic.length * 3 * 24}/>
</>;
