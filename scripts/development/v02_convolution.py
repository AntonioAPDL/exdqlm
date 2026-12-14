"""Audit exAL against a numerical convolution. Usage: python v02_convolution.py OUT."""
from math import exp, log, sqrt, pi, erfc
from pathlib import Path
import csv
import sys
import mpmath as mp
from scipy.integrate import quad

mp.mp.dps = 70
dest = Path(sys.argv[1])


def convolution(tau, gamma, x):
    # Convert from binary64, including when the shape is very near a boundary.
    g = abs(mp.mpf(gamma))
    t = mp.mpf(tau) if gamma >= 0 else 1 - mp.mpf(tau)
    z = x if gamma >= 0 else -x
    mass = mp.exp(g*g/2)*mp.erfc(g/mp.sqrt(2))
    p = t/mass
    q = 1-p
    h = float(g/q)
    p, q = float(p), float(q)
    norm = sqrt(2/pi)
    # x is in units of the baseline scale. For the reflected model h >= 0.
    # A integrates the negative AL residual term over half-normal draws
    # y >= max(z/h,0). B integrates positive residuals over 0 <= y <= z/h.
    # Translate to each mode and rescale to keep narrow peaks visible.
    if h == 0:
        A = exp(q*z) if z <= 0 else 0.
        B = exp(-p*z) if z > 0 else 0.
        F = float(z > 0)
    else:
        w = max(z/h, 0.)
        rate = max(1., w+q*h)
        A = norm/rate*exp(-.5*w*w + q*min(z, 0.))*quad(
            lambda u: exp(-(w+q*h)*u/rate-.5*(u/rate)**2), 0, 52,
            epsrel=3e-13, epsabs=1e-15)[0]
        mode = min(w,p*h)
        rate = max(1.,p*h-w)
        height = -.5*mode**2 - p*(z-h*mode if mode<w else 0.)
        B = norm/rate*exp(height)*quad(
            lambda u: exp((p*h-mode)*u/rate-.5*(u/rate)**2),
            -min(52.,mode*rate),min(52.,(w-mode)*rate),
            epsrel=3e-13,epsabs=1e-16)[0]
        F = 1-erfc(w/sqrt(2))
    density = p*q*(A+B)
    lower = F + p*A-q*B
    upper = 1-F - p*A+q*B
    if gamma < 0:
        lower,upper = upper,lower
    return log(density), log(lower), log(upper)


rows = []
with (dest/'oracle_inputs.csv').open() as f:
    for row in csv.DictReader(f):
        x = [float(row[k]) for k in ('level','shape','x')]
        ref = convolution(*x)
        for name, value in zip(('log_density','lower','upper'),ref):
            row[name+'_error'] = abs(float(row[name])-value)/(1+abs(value))
        rows.append(row)
with (dest/'convolution.csv').open('w') as f:
    out = csv.DictWriter(f,fieldnames=list(rows[0]))
    out.writeheader()
    out.writerows(rows)
for group in ('AL','ordinary','edge'):
    errors = [max(r[name+'_error'] for r in rows if r['kind']==group)
              for name in ('log_density','lower','upper')]
    print(group,errors)
    assert max(errors) < 1e-8
