#!/usr/bin/env python3
# folha.py PASTA SAIDA.png [colunas]: empilha as fotos da grava.sh pela hora de escrita, com o tempo de cada uma.
import os, sys
from PIL import Image, ImageDraw
pasta, saida = sys.argv[1], sys.argv[2]
fotos = sorted((os.path.join(pasta, f) for f in os.listdir(pasta) if f.endswith('.png')), key=os.path.getmtime)
if not fotos: sys.exit('sem fotos')
t0 = os.path.getmtime(fotos[0])
imgs = [Image.open(f).convert('RGB') for f in fotos]
w, h = imgs[0].size
folha = Image.new('RGB', (w + 70, h * len(imgs)), 'white')
d = ImageDraw.Draw(folha)
for i, (f, im) in enumerate(zip(fotos, imgs)):
    folha.paste(im, (70, i * h))
    d.text((4, i * h + h // 3), f'{os.path.getmtime(f) - t0:5.2f}', fill='black')
folha.save(saida)
print(len(imgs), 'quadros', saida)
