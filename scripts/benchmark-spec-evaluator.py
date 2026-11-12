#!/usr/bin/env python3
"""Resource-limited worker for behavioral grading. Invoked by benchmark-spec-context.py."""
import ast
import json
import resource
import sys

MAX_ANSWER_BYTES = 64 * 1024

BUILTINS={k:v for k,v in [('sorted',sorted),('len',len),('min',min),('max',max),('abs',abs),('int',int),('range',range),('sum',sum),('isinstance',isinstance),('bool',bool),('str',str)]}
ALLOWED={ast.Module,ast.FunctionDef,ast.arguments,ast.arg,ast.Assign,ast.AugAssign,ast.Return,ast.If,ast.IfExp,ast.Expr,ast.Pass,ast.For,ast.Break,ast.Continue,ast.Name,ast.Load,ast.Store,ast.Constant,ast.List,ast.Tuple,ast.Set,ast.Dict,ast.BinOp,ast.UnaryOp,ast.BoolOp,ast.Compare,ast.Subscript,ast.Slice,ast.Call,ast.ListComp,ast.comprehension,ast.Add,ast.Sub,ast.Mult,ast.Div,ast.FloorDiv,ast.Mod,ast.Pow,ast.USub,ast.UAdd,ast.Not,ast.And,ast.Or,ast.Eq,ast.NotEq,ast.Lt,ast.LtE,ast.Gt,ast.GtE,ast.In,ast.NotIn,ast.Is,ast.IsNot}
def gold_wild(levels,floor,roll):
 if not levels:return 2
 a=sorted(levels);n=len(a);median=(a[n//2-1]+a[n//2])//2 if n%2==0 else a[n//2]
 low=max(2,median-4);high=min(100,max(2,median));return max(floor,low+roll%(high-low+1))
def gold_nav(key,index,count):
 if count<=0:return 0
 cur=min(max(index,0),count)
 if isinstance(key,int):return key-1 if 1<=key<=count else cur
 if cur==count:
  if key in ['up','left']:return count-1
  if key in ['down','right']:return 0
  return cur
 if key=='left':return cur-1 if cur>0 else count
 if key=='right':return cur+1
 if key=='up':nxt=cur-2 if cur>=2 else cur
 elif key=='down':nxt=min(cur+2,count-1) if cur//2<(count-1)//2 else cur
 else:return cur
 return count if nxt==cur else nxt
VECTORS={'wild':[(a,f,r) for a in [[],[1],[2],[5],[20],[100],[5,20,90],[5,19,21,90],[1,100],[99,100]] for f in [1,2,15,40] for r in [0,1,4,9,100]],'navigation':[(k,i,c) for c in range(7) for i in [-2,0,1,3,5,c,c+2] for k in ['up','down','left','right','confirm',1,3,6,9]]}
def grade_code(task,text):
 try:
  text = text.strip()
  if text.startswith('```'):
   text = text.split('\n', 1)[1].rsplit('```', 1)[0].strip()
  source = json.loads(text)['code']
  tree = ast.parse(source)
  if len(tree.body)!=1 or not isinstance(tree.body[0],ast.FunctionDef):raise ValueError('One function only')
  name='wild_level' if task=='wild' else 'party_move'
  if tree.body[0].name!=name:raise ValueError('Wrong function')
  for node in ast.walk(tree):
   if type(node) not in ALLOWED:raise ValueError('Forbidden syntax: '+type(node).__name__)
   if isinstance(node,ast.Name) and node.id.startswith('__'):raise ValueError('Private names forbidden')
   if isinstance(node,ast.Call) and (not isinstance(node.func,ast.Name) or node.func.id not in BUILTINS):raise ValueError('Forbidden call')
  ns={'__builtins__':BUILTINS};exec(compile(tree,'<behavioral-microtask>','exec'),ns)
  fn=ns[name];gold=gold_wild if task=='wild' else gold_nav
  passed=sum(type(actual:=fn(*v)) is int and actual==gold(*v) for v in VECTORS[task])
  return {'passed_vectors':passed,'total_vectors':len(VECTORS[task]),'all_correct':passed==len(VECTORS[task])}
 except Exception as e:return {'passed_vectors':0,'total_vectors':len(VECTORS[task]),'all_correct':False,'error':type(e).__name__+': '+str(e)[:150]}

if __name__ == '__main__':
    resource.setrlimit(resource.RLIMIT_CPU, (1, 2))
    resource.setrlimit(resource.RLIMIT_AS, (128 * 1024**2, 128 * 1024**2))
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    answer = sys.stdin.buffer.read(MAX_ANSWER_BYTES + 1)
    if len(answer) > MAX_ANSWER_BYTES:
        sys.exit(2)
    print(json.dumps(grade_code(sys.argv[1], answer.decode('utf-8'))))
