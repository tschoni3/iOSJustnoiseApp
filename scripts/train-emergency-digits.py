"""Run with NumPy and mnist.npz from https://storage.googleapis.com/tensorflow/tf-keras-datasets/mnist.npz"""
import numpy as np
data = np.load('mnist.npz')
rng = np.random.default_rng(42)
def inputs(split):
    return data['x_'+split].reshape(-1,14,2,14,2).mean((2,4),dtype=np.float32).reshape(-1,196)/255
x, test = inputs('train'), inputs('test')
y = np.eye(10,dtype='f')[data['y_train']]
w,b,v,c = params = [rng.normal(0,.1,(196,96)).astype('f'),np.zeros(96,'f'),rng.normal(0,.1,(96,10)).astype('f'),np.zeros(10,'f')]
moment = [np.zeros_like(p) for p in params]
for epoch in range(24):
    for idx in np.array_split(rng.permutation(len(x)), 300):
        a = x[idx]
        h = np.maximum(0,a@w+b)
        z = h@v+c
        p = np.exp(z-z.max(1,keepdims=True))
        d = (p/p.sum(1,keepdims=True)-y[idx])/len(idx)
        g = (d@v.T)*(h>0)
        for t,m,grad in zip(params,moment,[a.T@g,g.sum(0),h.T@d,d.sum(0)]):
            m *= .9
            m += grad
            t -= (.06 if epoch<18 else .015)*m
pred = (np.maximum(0,test@w+b)@v+c).argmax(1)
print(np.mean(pred==data['y_test']))
with open('EmergencyDigits.bin','wb') as out:
    for t in params:
        t.T.astype('<f4').tofile(out)
